import Testing
@testable import LoveLog

struct AppleSignInTests {
    @Test func sha256MatchesKnownVectors() {
        #expect(AppleNonce.sha256("abc") == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(AppleNonce.sha256("") == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    @Test func randomNoncesAreTheRequestedLengthAndDiffer() {
        let a = AppleNonce.random(), b = AppleNonce.random()
        #expect(a.count == 32 && b.count == 32 && a != b)
        #expect(AppleNonce.random(length: 64).count == 64)
        let allowed = Set("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")
        #expect(Set(AppleNonce.random(length: 200)).isSubset(of: allowed))
    }

    @Test func nonceHashDiffersFromRawValue() {
        let raw = AppleNonce.random()
        #expect(AppleNonce.sha256(raw) != raw)
        #expect(AppleNonce.sha256(raw).count == 64)
    }
}
