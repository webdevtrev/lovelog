import SwiftUI

/// Five tabs. The system draws the Liquid Glass bar; the active tab takes the signed-in person's color.
struct MainTabView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        TabView {
            Tab("Discover", systemImage: "safari") {
                PlaceholderTab(title: "Discover", message: "Dates other couples chose to share will appear here.", id: "discover")
            }
            Tab("Plan", systemImage: "calendar") {
                PlaceholderTab(title: "Plan", message: "Save the first idea you'd like to try, together or on your own.", id: "plan")
            }
            Tab("Review", systemImage: "star") {
                PlaceholderTab(title: "Review", message: "Dates you've lived will wait here for your thoughts.", id: "review")
            }
            Tab("Memories", systemImage: "photo.on.rectangle") {
                PlaceholderTab(title: "Memories", message: "Reviewed dates and their photos will collect here.", id: "memories")
            }
            Tab("Us", systemImage: "heart") {
                PlaceholderTab(title: "Us", message: "Your profile and your partner live here.", id: "us") {
                    AppButton(title: "Sign out", kind: .secondary, id: "us-sign-out") { Task { await session.signOut() } }
                }
            }
        }
        .tint(session.personColor.color)
        .accessibilityIdentifier("main-tabs")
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
