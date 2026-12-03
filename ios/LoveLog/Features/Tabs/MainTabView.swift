import SwiftUI

/// Five tabs. The system draws the Liquid Glass bar; the active tab takes the signed-in person's color.
struct MainTabView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase
    @State private var reviewDot = ReviewDotStore()
    @State private var selection = AppTab.discover

    var body: some View {
        TabView(selection: $selection) {
            Tab("Discover", systemImage: "safari", value: AppTab.discover) {
                PlaceholderTab(title: "Discover", message: "Dates other couples chose to share will appear here.", id: "discover")
            }
            Tab("Plan", systemImage: "calendar", value: AppTab.plan) {
                PlaceholderTab(title: "Plan", message: "Save the first idea you'd like to try, together or on your own.", id: "plan")
            }
            Tab("Review", systemImage: "star", value: AppTab.review) {
                PlaceholderTab(title: "Review", message: "Dates you've lived will wait here for your thoughts.", id: "review")
            }
            .badge(reviewDot.showsDot ? Text(" ") : nil)
            .accessibilityValue(reviewDot.showsDot ? "Reviews waiting" : "")
            Tab("Memories", systemImage: "photo.on.rectangle", value: AppTab.memories) {
                PlaceholderTab(title: "Memories", message: "Reviewed dates and their photos will collect here.", id: "memories")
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
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await refreshDot() } } }
    }

    private func refreshDot() async { await reviewDot.refresh(session.apis.reviews, changes: session.changes) }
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
