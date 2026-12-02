import Foundation
import Supabase

/// The only error type views and stores ever see. API functions convert everything into one of these.
enum AppError: Error, Equatable, Sendable {
    /// No connection, timeout, or the server could not be reached.
    case network
    /// The database refused it: not signed in, not your data, or a row-level-security / grant denial.
    case notAllowed
    /// A rule was broken (already paired, duplicate, no such pending request ...). `message` is the
    /// database's own wording and is safe to map to friendly copy.
    case conflict(message: String)
    case unknown(message: String)

    /// Stable SQLSTATEs and the RPCs' own `raise exception` text.
    init(_ error: Error) {
        if let error = error as? AppError { self = error; return }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .timedOut, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .dataNotAllowed, .internationalRoamingOff:
                self = .network
            default:
                self = .unknown(message: urlError.localizedDescription)
            }
            return
        }
        if let pg = error as? PostgrestError {
            switch pg.code {
            case "42501", "PGRST301", "PGRST302":
                self = .notAllowed
            case "23505", "23503", "23514":
                self = .conflict(message: pg.message)
            case "P0001":
                self = pg.message == "not allowed" || pg.message == "not signed in" || pg.message == "admins only"
                    ? .notAllowed : .conflict(message: pg.message)
            default:
                self = .unknown(message: pg.message)
            }
            return
        }
        if let auth = error as? AuthError {
            self = .unknown(message: auth.localizedDescription)
            return
        }
        self = .unknown(message: String(describing: error))
    }

    var isNetwork: Bool { if case .network = self { true } else { false } }
}

extension SupabaseClient {
    /// Runs a call and rethrows any failure as an `AppError`.
    func perform<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        do { return try await operation() } catch { throw AppError(error) }
    }
}
