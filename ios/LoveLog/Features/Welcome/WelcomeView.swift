import AuthenticationServices
import SwiftUI

/// Sign in with Apple is the only login. Nothing else appears here: no pairing prompt, no marketing.
struct WelcomeView: View {
    @Environment(SessionStore.self) private var session
    @State private var rawNonce = ""
    @State private var message: String?

    var body: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
                .fill(PersonColor.rose.color)
                .frame(width: 72, height: 72)
                .overlay { Image(systemName: "heart.fill").font(.system(size: 30)).foregroundStyle(.white) }
                .accessibilityHidden(true)
            Text("Love Log").font(AppFont.display).foregroundStyle(Palette.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Plan, live, and remember meaningful dates — together or on your own.")
                .font(AppFont.body).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
                .padding(.horizontal, Spacing.m)
            Spacer()
            if let message {
                Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive).multilineTextAlignment(.center)
                    .accessibilityIdentifier("welcome-error")
            }
            SignInWithAppleButton(.signIn, onRequest: prepare, onCompletion: finish)
                .signInWithAppleButtonStyle(.black)
                .frame(height: 52)
                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                .accessibilityIdentifier("welcome-sign-in-apple")
            Text("By continuing, you agree to the Terms and Privacy Policy.")
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.center)
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
        .accessibilityIdentifier("welcome")
    }

    private func prepare(_ request: ASAuthorizationAppleIDRequest) {
        message = nil
        rawNonce = AppleNonce.random()
        request.requestedScopes = [.fullName, .email]
        request.nonce = AppleNonce.sha256(rawNonce)
    }

    private func finish(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }   // closing Apple's sheet isn't an error
            message = "Sign in didn't work. Please try again."
        case .success(let authorization):
            guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential, let credential = AppleCredential(apple) else {
                message = "Apple didn't send what we need. Please try again."
                return
            }
            let nonce = rawNonce
            Task {
                if let error = await session.signInWithApple(credential, rawNonce: nonce) {
                    message = error == .network ? "You're offline. Check your connection and try again." : "Sign in didn't work. Please try again."
                }
            }
        }
    }
}
