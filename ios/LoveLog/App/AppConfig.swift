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

    static let supabaseAnonKey: String = {
        guard let key = Bundle.main.object(forInfoDictionaryKey: "SUPABASE_ANON_KEY") as? String, !key.isEmpty else {
            preconditionFailure("SUPABASE_ANON_KEY missing from Info.plist (check ios/Config/*.xcconfig)")
        }
        return key
    }()
}
