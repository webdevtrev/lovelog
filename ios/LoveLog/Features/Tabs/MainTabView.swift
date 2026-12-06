import SwiftUI

/// Five tabs. The system draws the Liquid Glass bar; the active tab takes the signed-in person's color.
struct MainTabView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewDot = ReviewDotStore()
    @State private var selection = AppConfig.communityEnabled ? AppTab.discover : AppTab.plan
    @State private var offeringShare = false

    var body: some View {
        // Right after onboarding the couple may not be loaded yet; no tab is shown on a guess.
        if session.isRelationshipKnown {
            tabs
        } else {
            Group {
                if let error = session.relationshipError {
                    ErrorState(error: error, retry: { Task { await session.refreshRelationship() } }, id: "relationship-error")
                } else {
                    SkeletonList(id: "relationship-loading").padding(Spacing.m)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.paper)
            .task { await session.refreshRelationship() }
        }
    }

    private var tabs: some View {
        // Plan, Review and Memories start over when the couple changes: nothing from a past one may linger,
        // not a cached list and not an open screen.
        TabView(selection: $selection) {
            if AppConfig.communityEnabled {
                Tab("Discover", systemImage: "safari", value: AppTab.discover) {
                    DiscoverView()
                }
            }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                PlanView().id(session.couple?.id)
            }
            Tab("Review", systemImage: "star", value: AppTab.review) {
                ReviewView().id(session.couple?.id)
            }
            .badge(reviewDot.showsDot ? Text(" ") : nil)
            .accessibilityValue(reviewDot.showsDot ? "Reviews waiting" : "")
            Tab("Memories", systemImage: "photo.on.rectangle", value: AppTab.memories) {
                MemoriesView().id(session.couple?.id)
            }
            Tab("Us", systemImage: "heart", value: AppTab.us) {
                UsView()
            }
        }
        .tint(session.personColor.color)
        .accessibilityIdentifier("main-tabs")
        .task { await session.refreshRelationship() }
        .task(id: session.changes.version(.reviews)) { await refreshDot() }
        .onChange(of: selection) { Task { await refreshDot() } }
        .task(id: ShareKey(couple: session.couple?.id, busy: session.isPairingSheetOpen)) { await offerSharing() }
        .sheet(isPresented: $offeringShare) { ShareIdeasView { offeringShare = false } }
        .onChange(of: scenePhase) {
            if scenePhase == .active { Task { await session.refresh(); await refreshDot() } }
        }
    }

    private struct ShareKey: Equatable { let couple: UUID?; let busy: Bool }

    /// Once per couple, and only if there is something to share. Whoever sent the request sees it when the
    /// app notices the accept; whoever accepted sees it inside that sheet.
    private func offerSharing() async {
        guard let couple = session.couple?.id, let partner = session.partner, !partner.isPhoneOnly,
              !session.isPairingSheetOpen, !ShareOffer.wasMade(couple), let me = session.profile?.id,
              let solo = try? await session.apis.ideas.solo(me: me), !session.isPairingSheetOpen else { return }
        ShareOffer.record(couple)
        offeringShare = !solo.isEmpty
    }

    private func refreshDot() async {
        guard let me = session.profile?.id else { return }
        await reviewDot.refresh(session.apis.reviews, me: me, phonePartner: session.offlinePartner?.id, changes: session.changes)
    }
}

enum AppTab: Hashable { case discover, plan, review, memories, us }

/// SwiftUI badges are red. The design calls for a quiet gold dot, so the (blank) badge is recolored through
/// UIKit's appearance proxy, which only affects tab bars created afterwards: call this at app launch.
enum TabBadgeStyle {
    @MainActor static func apply() {
        let appearance = UITabBarAppearance()
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            for state in [layout.normal, layout.selected] {
                state.badgeBackgroundColor = UIColor(Palette.gold)
                state.badgeTextAttributes = [.font: UIFont.systemFont(ofSize: 5)]     // shrinks the blank badge to a dot
            }
        }
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
        UITabBarItem.appearance().badgeColor = UIColor(Palette.gold)
    }
}

/// Stands in for each tab until its phase builds the real screen.
private struct PlaceholderTab<Footer: View>: View {
    let title: String
    let message: String
    let id: String
    @ViewBuilder var footer: Footer

    init(title: String, message: String, id: String, @ViewBuilder footer: () -> Footer) {
        self.title = title; self.message = message; self.id = id; self.footer = footer()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.m) {
                    EmptyState(title: title, message: message, id: "\(id)-empty")
                    footer
                }
                .padding(Spacing.m)
            }
            .background(Palette.paper)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
        .accessibilityIdentifier("tab-\(id)")
    }
}

extension PlaceholderTab where Footer == EmptyView {
    init(title: String, message: String, id: String) {
        self.init(title: title, message: message, id: id) { EmptyView() }
    }
}
