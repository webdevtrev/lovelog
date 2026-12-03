#if DEBUG
import Foundation
import Supabase

/// Debug-only test sign-in for Maestro and UI tests: launch with `-uiTestUser jordan` and the app signs in
/// as `<handle>@lovelog.test` (password `password123`, from `supabase/seed.sql`) using in-memory auth
/// storage, so nothing is written to the Keychain. The whole file is compiled out of Release builds.
enum DebugSignIn {
    static var requestedHandle: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let flag = args.firstIndex(of: "-uiTestUser"), args.indices.contains(flag + 1) else { return nil }
        return args[flag + 1]
    }

    /// `-uiTestUser new` creates a brand-new account with no profile, to walk onboarding from the start.
    static func signIn(_ client: SupabaseClient, handle: String) async throws -> Session {
        if handle == "new" {
            let email = "new-\(UUID().uuidString.prefix(8).lowercased())@lovelog.test"
            _ = try await client.auth.signUp(email: email, password: "password123")
            return try await client.auth.signIn(email: email, password: "password123")
        }
        return try await client.auth.signIn(email: "\(handle)@lovelog.test", password: "password123")
    }

    /// Returns the signed-in client, or nil when the launch argument is absent.
    static func signInIfRequested() async throws -> (client: SupabaseClient, userId: UUID)? {
        guard let handle = requestedHandle else { return nil }
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        let session = try await signIn(client, handle: handle)
        return (client, session.user.id)
    }
}
#endif
