import Foundation

/// A place on the map. The database stores `geography(point, 4326)`; PostgREST returns it as
/// hex EWKB (or GeoJSON when asked), and expects EWKT when writing.
struct GeoPoint: Codable, Sendable, Hashable {
    var latitude: Double
    var longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let hex = try? container.decode(String.self) {
            guard let point = GeoPoint(ewkbHex: hex) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unreadable EWKB point: \(hex)")
            }
            self = point
        } else {
            let geo = try container.decode(GeoJSON.self)
            guard geo.type == "Point", geo.coordinates.count == 2 else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected a GeoJSON Point")
            }
            self.init(latitude: geo.coordinates[1], longitude: geo.coordinates[0])
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(ewkt)
    }

    /// `SRID=4326;POINT(lon lat)`, accepted by Postgres for geography columns and parameters.
    var ewkt: String { "SRID=4326;POINT(\(longitude) \(latitude))" }

    private struct GeoJSON: Decodable {
        let type: String
        let coordinates: [Double]
    }

    /// Parses a hex-encoded EWKB/WKB point (little or big endian, optional SRID).
    init?(ewkbHex hex: String) {
        guard hex.count % 2 == 0 else { return nil }
        var bytes = [UInt8]()
        bytes.reserveCapacity(hex.count / 2)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        guard bytes.count >= 21 else { return nil }
        let little = bytes[0] == 1
        func uint32(_ at: Int) -> UInt32 {
            let slice = bytes[at..<at + 4]
            return little ? slice.reversed().reduce(0) { $0 << 8 | UInt32($1) } : slice.reduce(0) { $0 << 8 | UInt32($1) }
        }
        func double(_ at: Int) -> Double {
            let slice = bytes[at..<at + 8]
            let bits = little ? slice.reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) } : slice.reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            return Double(bitPattern: bits)
        }
        let type = uint32(1)
        var offset = 5
        if type & 0x2000_0000 != 0 { offset += 4 }            // SRID present
        guard type & 0xFF == 1, bytes.count >= offset + 16 else { return nil }   // a Point
        self.init(latitude: double(offset + 8), longitude: double(offset))
    }
}
