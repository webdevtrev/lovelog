import Foundation
import Supabase

/// Builds the one Supabase client the app uses. Snake_case columns decode into camelCase models,
/// and timestamps arrive with microseconds (`2026-12-02T19:54:36.272704+00:00`) or as bare dates.
enum Backend {
    static func makeClient(
        url: URL = AppConfig.supabaseURL,
        anonKey: String = AppConfig.supabaseAnonKey,
        authStorage: (any AuthLocalStorage)? = nil
    ) -> SupabaseClient {
        let options = SupabaseClientOptions(
            db: .init(encoder: makeEncoder(), decoder: makeDecoder()),
            auth: authStorage.map { .init(storage: $0, emitLocalSessionAsInitialSession: true) }
                ?? .init(emitLocalSessionAsInitialSession: true)
        )
        return SupabaseClient(supabaseURL: url, supabaseKey: anonKey, options: options)
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            guard let date = DateParsing.parse(raw) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Unreadable date: \(raw)"))
            }
            return date
        }
        return decoder
    }

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

enum DateParsing {
    // ISO8601DateFormatter is documented as thread-safe for parsing.
    nonisolated(unsafe) private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    nonisolated(unsafe) private static let dateOnly: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()

    static func parse(_ raw: String) -> Date? {
        if raw.count == 10 { return dateOnly.date(from: raw) }
        if let date = withFraction.date(from: raw) ?? plain.date(from: raw) { return date }
        // Postgres can emit 6 fractional digits and "+00" offsets; trim to what the formatter accepts.
        let trimmed = raw.replacingOccurrences(of: #"(\.\d{3})\d+"#, with: "$1", options: .regularExpression)
        return withFraction.date(from: trimmed) ?? plain.date(from: trimmed)
    }
}

/// Keeps a session in memory only. Used by tests and the debug test sign-in, so signing in as
/// different seeded people never touches the Keychain.
final class MemoryAuthStorage: AuthLocalStorage, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: Data] = [:]

    func store(key: String, value: Data) throws { lock.withLock { values[key] = value } }
    func retrieve(key: String) throws -> Data? { lock.withLock { values[key] } }
    func remove(key: String) throws { _ = lock.withLock { values.removeValue(forKey: key) } }
}

typealias RPCArgs = [String: AnyJSON]

extension AnyJSON {
    static func uuid(_ value: UUID) -> AnyJSON { .string(value.uuidString.lowercased()) }
    static func uuids(_ values: [UUID]) -> AnyJSON { .array(values.map(uuid)) }
    static func date(_ value: Date) -> AnyJSON { .string(value.formatted(.iso8601)) }
}
