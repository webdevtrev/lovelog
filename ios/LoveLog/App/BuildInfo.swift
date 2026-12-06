import Foundation

/// Which build this is, so a TestFlight install can be matched to a commit. The build number, commit and dirty
/// flag are stamped into Info.plist at build time (`ios/scripts/stamp_version.sh`); the version is `MARKETING_VERSION`.
struct BuildInfo: Equatable, Sendable {
    var version: String
    var build: String
    var commit: String?
    var hasUncommittedChanges: Bool
    var isDebug: Bool
    var backendHost: String?

    static let current = BuildInfo(info: Bundle.main.infoDictionary ?? [:], isDebug: {
        #if DEBUG
        true
        #else
        false
        #endif
    }())

    init(version: String, build: String, commit: String?, hasUncommittedChanges: Bool, isDebug: Bool, backendHost: String?) {
        self.version = version; self.build = build; self.commit = commit
        self.hasUncommittedChanges = hasUncommittedChanges; self.isDebug = isDebug; self.backendHost = backendHost
    }

    init(info: [String: Any], isDebug: Bool) {
        let commit = (info["LoveLogGitCommit"] as? String).flatMap { $0.isEmpty || $0 == "unknown" ? nil : $0 }
        self.init(version: info["CFBundleShortVersionString"] as? String ?? "?",
                  build: info["CFBundleVersion"] as? String ?? "?",
                  commit: commit,
                  hasUncommittedChanges: (info["LoveLogGitDirty"] as? String) == "YES",
                  isDebug: isDebug,
                  backendHost: (info["SUPABASE_URL"] as? String).flatMap { URL(string: $0)?.host })
    }

    /// "0.1.0 (412)"
    var versionLine: String { "\(version) (\(build))" }

    /// "Release · abc1234 · uncommitted changes"
    var detailLine: String {
        var parts = [isDebug ? "Debug" : "Release"]
        if let commit { parts.append(commit) }
        if hasUncommittedChanges { parts.append("uncommitted changes") }
        return parts.joined(separator: " · ")
    }

    /// "local stack" for a simulator build, otherwise the host the app talks to.
    var backendLine: String? {
        guard let backendHost else { return nil }
        return ["127.0.0.1", "localhost"].contains(backendHost) ? "local stack" : backendHost
    }

    /// Everything on one line, for pasting into a bug report.
    var summary: String {
        ([ "Love Log \(versionLine)", detailLine ] + [backendLine].compactMap { $0 }).joined(separator: " · ")
    }
}
