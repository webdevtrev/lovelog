import AuthenticationServices
import CryptoKit
import Foundation

/// The nonce pair for Sign in with Apple: Apple gets the SHA-256 hash, Supabase gets the raw value, and
/// Supabase checks that the hash inside Apple's ID token matches. This stops a stolen token being replayed.
enum AppleNonce {
    private static let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-._")

    /// A cryptographically random string, 32 characters by default.
    static func random(length: Int = 32) -> String {
        precondition(length > 0)
        var result = ""
        while result.count < length {
            var bytes = [UInt8](repeating: 0, count: 16)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
                fatalError("Unable to generate a secure random nonce")
            }
            for byte in bytes where result.count < length && Int(byte) < alphabet.count * (256 / alphabet.count) {
                result.append(alphabet[Int(byte) % alphabet.count])   // rejection sampling: no modulo bias
            }
        }
        return result
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// The name Apple gave on first sign-in. Love Log only ever asks for a first name.
struct AppleName: Sendable, Equatable {
    var given: String?
    var full: String?

    /// The given name; for accounts that only kept the full one, its first word (imperfect for some names, but
    /// the field stays editable). Empty when there's neither. Capped at what `profiles.name` holds.
    var firstName: String {
        let given = (given ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let first = given.isEmpty ? (full ?? "").split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "" : given
        return String(first.prefix(50))
    }
}

/// What a successful Apple authorization gives the app.
struct AppleCredential: Sendable {
    let idToken: String
    /// Sent to the Edge Function that stores Apple's refresh token for account deletion (P1.1).
    let authorizationCode: String?
    /// Apple sends the name only on the very first authorization for this app, so it must be saved then.
    let fullName: String?
    /// Kept apart from `fullName`: once formatted into one string the split can't be recovered.
    let givenName: String?

    init(idToken: String, authorizationCode: String?, fullName: String?, givenName: String?) {
        self.idToken = idToken
        self.authorizationCode = authorizationCode
        self.fullName = fullName
        self.givenName = givenName
    }

    init?(_ credential: ASAuthorizationAppleIDCredential) {
        guard let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else { return nil }
        let name = credential.fullName.flatMap { components -> String? in
            let formatted = PersonNameComponentsFormatter.localizedString(from: components, style: .default).trimmingCharacters(in: .whitespaces)
            return formatted.isEmpty ? nil : formatted
        }
        self.init(
            idToken: idToken,
            authorizationCode: credential.authorizationCode.flatMap { String(data: $0, encoding: .utf8) },
            fullName: name,
            givenName: credential.fullName?.givenName.flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}
