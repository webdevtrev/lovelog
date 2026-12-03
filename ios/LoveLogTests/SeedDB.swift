import Foundation
import Supabase
@testable import LoveLog

/// Talks to the local Supabase stack seeded by `supabase/seed.sql` (everyone: `<handle>@lovelog.test` / `password123`).
/// Start it with `supabase start` (the seed loads on `supabase db reset`).
enum SeedDB {
    static let password = "password123"

    /// Seeded people (profile id == auth id).
    enum Person {
        static let jordan = UUID(uuidString: "a0000000-0000-4000-8000-000000000001")!
        static let sam = UUID(uuidString: "a0000000-0000-4000-8000-000000000002")!
        static let riley = UUID(uuidString: "a0000000-0000-4000-8000-000000000003")!
        static let dana = UUID(uuidString: "a0000000-0000-4000-8000-000000000004")!
        static let morgan = UUID(uuidString: "a0000000-0000-4000-8000-000000000005")!
        static let casey = UUID(uuidString: "a0000000-0000-4000-8000-000000000006")!
    }

    enum Idea {
        static let pastaDinner = UUID(uuidString: "10000000-0000-4000-8000-000000000001")!
        static let kayak = UUID(uuidString: "10000000-0000-4000-8000-000000000002")!
        static let sunsetHike = UUID(uuidString: "10000000-0000-4000-8000-000000000003")!
        static let pottery = UUID(uuidString: "10000000-0000-4000-8000-000000000004")!
        static let surprise = UUID(uuidString: "10000000-0000-4000-8000-000000000005")!
        static let rileyMarket = UUID(uuidString: "10000000-0000-4000-8000-000000000011")!
        static let rileyMuseum = UUID(uuidString: "10000000-0000-4000-8000-000000000012")!
        static let danaGames = UUID(uuidString: "10000000-0000-4000-8000-000000000021")!
        static let danaPicnic = UUID(uuidString: "10000000-0000-4000-8000-000000000022")!
        static let caseyCrawl = UUID(uuidString: "10000000-0000-4000-8000-000000000031")!
    }

    /// True when the local stack answers; contract tests are skipped (not failed) when it doesn't.
    static let isReachable: Bool = {
        var request = URLRequest(url: AppConfig.supabaseURL.appendingPathComponent("auth/v1/health"))
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.timeoutInterval = 2
        let semaphore = DispatchSemaphore(value: 0)
        let reached = LockedBox(false)
        URLSession.shared.dataTask(with: request) { _, response, _ in
            reached.value = (response as? HTTPURLResponse)?.statusCode == 200
            semaphore.signal()
        }.resume()
        _ = semaphore.wait(timeout: .now() + 3)
        return reached.value
    }()

    /// True when `supabase functions serve` is running, so Edge Function tests can run; they're skipped otherwise.
    static let functionsServed: Bool = {
        var request = URLRequest(url: AppConfig.supabaseURL.appendingPathComponent("functions/v1/delete-account"))
        request.httpMethod = "POST"
        request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(AppConfig.supabaseAnonKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 4
        let semaphore = DispatchSemaphore(value: 0)
        let reached = LockedBox(false)
        URLSession.shared.dataTask(with: request) { data, response, _ in
            let body = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            reached.value = (response as? HTTPURLResponse)?.statusCode == 401 && body.contains("not signed in")
            semaphore.signal()
        }.resume()
        _ = semaphore.wait(timeout: .now() + 5)
        return reached.value
    }()

    struct Session {
        let client: SupabaseClient
        let apis: APIs
        let userId: UUID
    }

    static func signIn(_ handle: String) async throws -> Session {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        let session = try await client.auth.signIn(email: "\(handle)@lovelog.test", password: password)
        return Session(client: client, apis: APIs(client: client), userId: session.user.id)
    }

    static func signedOut() -> Session {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        return Session(client: client, apis: APIs(client: client), userId: UUID())
    }
}

final class LockedBox<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value
    init(_ value: Value) { stored = value }
    var value: Value {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
