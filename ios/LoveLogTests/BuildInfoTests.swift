import Testing
@testable import LoveLog

struct BuildInfoTests {
    private func info(_ extra: [String: Any] = [:]) -> [String: Any] {
        ["CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "412", "LoveLogGitCommit": "abc1234",
         "LoveLogGitDirty": "NO", "SUPABASE_URL": "https://abcd.supabase.co"].merging(extra) { $1 }
    }

    @Test func readsTheStampedValuesAndFormatsThem() {
        let build = BuildInfo(info: info(), isDebug: false)
        #expect(build.versionLine == "0.1.0 (412)")
        #expect(build.detailLine == "Release · abc1234")
        #expect(build.backendLine == "abcd.supabase.co")
        #expect(build.summary == "Love Log 0.1.0 (412) · Release · abc1234 · abcd.supabase.co")
    }

    @Test func aDirtyDebugBuildAgainstTheLocalStackSaysSo() {
        let build = BuildInfo(info: info(["LoveLogGitDirty": "YES", "SUPABASE_URL": "http://127.0.0.1:54321"]), isDebug: true)
        #expect(build.detailLine == "Debug · abc1234 · uncommitted changes")
        #expect(build.backendLine == "local stack")
    }

    @Test func aBuildWithoutTheStampStillShowsAVersion() {
        let build = BuildInfo(info: ["CFBundleShortVersionString": "0.1.0", "CFBundleVersion": "1"], isDebug: false)
        #expect(build.versionLine == "0.1.0 (1)")
        #expect(build.detailLine == "Release")
        #expect(build.backendLine == nil)
    }
}
