import Foundation
import Testing
@testable import LoveLog

struct ModelParsingTests {
    @Test func appConfigIsPresent() {
        #expect(AppConfig.supabaseURL.scheme != nil)
    }

    @Test func parsesPostgresTimestampsAndDates() throws {
        let micro = try #require(DateParsing.parse("2026-12-02T19:54:36.272704+00:00"))
        #expect(abs(micro.timeIntervalSince1970 - 1_796_241_276.272) < 0.01)
        #expect(DateParsing.parse("2026-12-02T19:54:36+00:00") != nil)
        #expect(DateParsing.parse("2026-12-02T19:54:36.5Z") != nil)
        let day = try #require(DateParsing.parse("2024-01-01"))
        #expect(day.timeIntervalSince1970 == 1_704_067_200)
        #expect(DateParsing.parse("not a date") == nil)
    }

    @Test func decodesEWKBPoint() throws {
        // Portland, as PostgREST returns a geography(point, 4326) column.
        let point = try #require(GeoPoint(ewkbHex: "0101000020E61000009EEFA7C64BAB5EC0D044D8F0F4C24640"))
        #expect(abs(point.longitude - -122.6765) < 1e-9)
        #expect(abs(point.latitude - 45.5231) < 1e-9)
        #expect(GeoPoint(ewkbHex: "zz") == nil)
    }

    @Test func decodesGeoJSONAndEncodesEWKT() throws {
        let json = #"{"type":"Point","coordinates":[-122.6765,45.5231]}"#.data(using: .utf8)!
        let point = try JSONDecoder().decode(GeoPoint.self, from: json)
        #expect(point == GeoPoint(latitude: 45.5231, longitude: -122.6765))
        #expect(point.ewkt == "SRID=4326;POINT(-122.6765 45.5231)")
    }

    @Test func mapsDatabaseErrorsToAppErrors() {
        #expect(AppError(URLError(.notConnectedToInternet)) == .network)
        #expect(AppError(URLError(.timedOut)) == .network)
        #expect(AppError(AppError.notAllowed) == .notAllowed)
    }
}
