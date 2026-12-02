#if DEBUG
import SwiftUI

/// Debug-only: every core component in one scroll, in both person colors. Opens on launch of a debug
/// build until the real app shell exists (P1.2); Maestro and snapshot tests also point here.
struct ComponentCatalog: View {
    @State private var rating = 3
    @State private var person: PersonColor = .rose

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.xl) {
                header
                section("Buttons") {
                    HStack(spacing: Spacing.s) {
                        AppButton(title: "Save idea", id: "catalog-primary") {}
                        AppButton(title: "Not now", kind: .secondary, id: "catalog-secondary") {}
                    }
                    AppButton(title: "Share to community", kind: .text, id: "catalog-text") {}
                    HStack(spacing: Spacing.s) {
                        AppButton(title: "Delete account", kind: .destructive, id: "catalog-destructive") {}
                        AppButton(title: "Disabled", id: "catalog-disabled") {}.disabled(true)
                    }
                }
                section("Badges") {
                    HStack { Badge(text: "planned"); Badge(text: "needs review", style: .needsReview); Badge(text: "archived", style: .neutral) }
                }
                section("Stars") {
                    StarRating(rating: 4, id: "catalog-stars-display")
                    StarRating(rating: rating, onSelect: { rating = $0 }, id: "catalog-stars-input")
                }
                section("Seam ring") {
                    HStack(spacing: Spacing.l) {
                        SeamRing(style: .paired(.rose, .teal), initials: "JS", accessibilityText: "Jordan and Sam, paired", id: "catalog-ring-paired")
                        SeamRing(style: .solo(.rose), initials: "R", accessibilityText: "Riley", id: "catalog-ring-solo")
                    }
                }
                section("Idea cards") {
                    IdeaCard(title: "Rooftop dinner, downtown", meta: "Sat, Aug 2 · added by Jordan", badge: Badge(text: "planned"), creatorColor: .rose, id: "catalog-card-planned")
                    IdeaCard(title: "Hike to the overlook", meta: "Completed jul 12 · your review pending",
                             badge: Badge(text: "needs review", style: .needsReview), creatorColor: .teal, rating: .owed, id: "catalog-card-review")
                }
                section("Partner ratings") {
                    PartnerRatings(entries: [
                        .init(name: "Jordan", color: .rose, state: .rated(5)),
                        .init(name: "Sam", color: .teal, state: .hiddenUntilYouReview),
                    ], id: "catalog-ratings-hidden")
                    PartnerRatings(entries: [
                        .init(name: "Jordan", color: .rose, state: .rated(5)),
                        .init(name: "Sam", color: .teal, state: .rated(4)),
                    ], id: "catalog-ratings-both")
                }
                section("Empty and error states") {
                    EmptyState(title: "Nothing planned yet", message: "Save the first idea you'd like to try together, or on your own.",
                               actionTitle: "Add an idea", action: {}, id: "catalog-empty")
                    ErrorState(error: .network, retry: {}, id: "catalog-error")
                }
                section("Sheet header") {
                    SheetHeader(title: "New idea", onCancel: {}, actionTitle: "Save", onAction: {}, id: "catalog-sheet")
                        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
                }
            }
            .padding(Spacing.m)
        }
        .background(Palette.paper)
        .personColor(person)
        .accessibilityIdentifier("component-catalog")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("Components").font(AppFont.display).foregroundStyle(Palette.ink)
            Picker("Person color", selection: $person) {
                ForEach(PersonColor.launch) { Text($0.key.capitalized).tag($0) }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("catalog-person-color")
            BackendStatus()
            TestUserStatus()
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            Text(title.uppercased()).font(AppFont.data).foregroundStyle(Palette.inkSoft)
            content()
        }
    }
}

/// Proves the build is talking to the configured Supabase (local in Dev).
private struct BackendStatus: View {
    @State private var text = "Checking Supabase…"

    var body: some View {
        Text(text)
            .font(AppFont.data)
            .foregroundStyle(Palette.inkSoft)
            .accessibilityIdentifier("catalog-backend-status")
            .task {
                var request = URLRequest(url: AppConfig.supabaseURL.appendingPathComponent("auth/v1/health"))
                request.setValue(AppConfig.supabaseAnonKey, forHTTPHeaderField: "apikey")
                request.timeoutInterval = 3
                let host = AppConfig.supabaseURL.host() ?? "?"
                do {
                    let (_, response) = try await URLSession.shared.data(for: request)
                    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                    text = status == 200 ? "Supabase reachable · \(host)" : "Supabase answered \(status) · \(host)"
                } catch {
                    text = "Supabase unreachable · \(host)"
                }
            }
    }
}

/// Shows who the `-uiTestUser` launch argument signed in, so Maestro can assert the debug sign-in worked.
private struct TestUserStatus: View {
    @State private var text = ""

    var body: some View {
        Text(text)
            .font(AppFont.data)
            .foregroundStyle(Palette.inkSoft)
            .accessibilityIdentifier("catalog-test-user")
            .task {
                guard let handle = DebugSignIn.requestedHandle else { return }
                do {
                    guard let signedIn = try await DebugSignIn.signInIfRequested() else { return }
                    let profile = try await APIs(client: signedIn.client).profiles.myProfile(authUserId: signedIn.userId)
                    text = "Signed in as \(profile?.name ?? "?") (\(handle))"
                } catch {
                    text = "Test sign-in failed (\(handle))"
                }
            }
    }
}

#Preview("Catalog") { ComponentCatalog() }
#endif
