import Foundation

/// Per-environment values injected from `ios/Config/*.xcconfig` through Info.plist.
enum AppConfig {
    static let supabaseURL: URL = {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_URL") as? String,
              let url = URL(string: raw) else {
            preconditionFailure("SUPABASE_URL missing from Info.plist (check ios/Config/*.xcconfig)")
        }
        return url
    }()

    /// Discover and Publish. Off in Prod builds until moderation is in place.
    static let communityEnabled = (Bundle.main.object(forInfoDictionaryKey: "COMMUNITY_ENABLED") as? String) == "YES"

    /// nil until a support address is configured.
    static let supportEmail: String? = {
        let raw = (Bundle.main.object(forInfoDictionaryKey: "SUPPORT_EMAIL") as? String)?.trimmingCharacters(in: .whitespaces)
        return raw?.contains("@") == true ? raw : nil
    }()

    static let supabaseAnonKey: String = {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String, !key.isEmpty else {
            preconditionFailure("SUPABASE_ANON_KEY missing from Info.plist (check ios/Config/*.xcconfig)")
        }
        return key
    }()
}
