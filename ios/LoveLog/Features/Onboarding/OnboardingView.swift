import SwiftUI

/// Placeholder until P1.3 builds the name → handle → color → pair steps. It already resumes from the
/// saved step and offers a way out, so routing can be tested end to end.
struct OnboardingView: View {
    let profile: Profile?
    @Environment(SessionStore.self) private var session

    var body: some View {
        VStack(spacing: Spacing.m) {
            Spacer()
            Text("Let's set you up").font(AppFont.display).foregroundStyle(Palette.ink)
            Text("Step: \(profile?.onboardingStep.rawValue ?? "name")")
                .font(AppFont.data).foregroundStyle(Palette.inkSoft)
                .accessibilityIdentifier("onboarding-step")
            Spacer()
            AppButton(title: "Sign out", kind: .secondary, fullWidth: true, id: "onboarding-sign-out") {
                Task { await session.signOut() }
            }
        }
        .padding(Spacing.l)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper)
        .accessibilityIdentifier("onboarding")
    }
}
