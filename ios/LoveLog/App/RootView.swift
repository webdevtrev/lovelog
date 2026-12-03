import SwiftUI

/// Top-level router. No session → welcome; no profile or unfinished onboarding → onboarding; else the tabs.
struct RootView: View {
    @State private var session = SessionStore.makeDefault()

    var body: some View {
        Group {
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-showCatalog") || UserDefaults.standard.bool(forKey: "showCatalog") {
                ComponentCatalog()
            } else {
                content
            }
            #else
            content
            #endif
        }
        .environment(session)
        .personColor(session.personColor)
        .task { await session.start() }
    }

    @ViewBuilder private var content: some View {
        switch session.phase {
        case .launching:
            Palette.paper.ignoresSafeArea()
                .overlay { Image(systemName: "heart.fill").font(.system(size: 28)).foregroundStyle(PersonColor.rose.color) }
                .accessibilityIdentifier("launching")
        case .signedOut:
            WelcomeView()
        case .onboarding(let profile):
            OnboardingView(profile: profile)
        case .ready:
            MainTabView()
        case .failed(let error):
            ErrorState(error: error, retry: { Task { await session.restore() } }, id: "launch-error")
                .frame(maxHeight: .infinity)
                .background(Palette.paper)
        }
    }
}

#Preview {
    RootView()
}
