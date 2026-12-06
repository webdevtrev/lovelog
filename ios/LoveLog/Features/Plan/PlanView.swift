import SwiftUI

struct PlanView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = PlanStore()
    @State private var adding = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Plan").font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Text(session.couple == nil ? "Your dates, all in one place." : "Planned together, and on your own.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
                .padding(.bottom, Spacing.xxl + Spacing.l)             // room under the add button
            }
            .background(Palette.paper)
            .refreshable { await refresh(force: true) }
            .overlay(alignment: .bottomTrailing) { addButton }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Idea.self) { IdeaDetailView(idea: $0) }
        }
        .accessibilityIdentifier("tab-plan")
        .task(id: TaskKey(version: session.changes.version(.plan), couple: session.couple?.id)) { await refresh() }
        .sheet(isPresented: $adding) { IdeaEditorView() }
    }

    private struct TaskKey: Equatable { let version: Int; let couple: UUID? }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .idle, .loading:
            SkeletonList(id: "plan-loading")
        case .failed(let error):
            ErrorState(error: error, retry: { Task { await refresh(force: true) } }, id: "plan-error")
        case .loaded:
            let groups = store.groups
            if groups.isEmpty {
                EmptyState(title: "Nothing planned yet", message: "Save the first idea you'd like to try.",
                           actionTitle: "Add an idea", action: { adding = true }, id: "plan-empty")
            } else {
                ForEach(groups.upcoming) { card($0) }
                if !groups.lived.isEmpty {
                    Text("LIVED").font(AppFont.data).foregroundStyle(Palette.inkSoft)
                        .padding(.top, Spacing.xs).accessibilityAddTraits(.isHeader)
                    ForEach(groups.lived) { card($0) }
                }
            }
        }
    }

    private func card(_ idea: Idea) -> some View {
        NavigationLink(value: idea) { IdeaSummaryCard(idea: idea) }
            .buttonStyle(.plain)
    }

    private var addButton: some View {
        Button { adding = true } label: {
            Image(systemName: "plus").font(.title2.weight(.semibold)).foregroundStyle(.white)
                .frame(width: 56, height: 56)
                .background(session.personColor.color, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .padding(Spacing.m)
        .accessibilityLabel("New idea")
        .accessibilityIdentifier("plan-add")
    }

    private func refresh(force: Bool = false) async {
        guard let me = session.profile?.id else { return }
        if force { await session.refreshRelationship() }
        await store.refresh(api: session.apis.ideas, me: me, couple: session.couple?.id, changes: session.changes, force: force)
    }
}

/// An idea as it appears in lists. Colors and names come from profiles at draw time.
struct IdeaSummaryCard: View {
    @Environment(SessionStore.self) private var session
    let idea: Idea

    var body: some View {
        IdeaCard(title: idea.title,
                 meta: IdeaText.addedBy(idea, me: session.profile?.id, paired: session.couple != nil,
                                        name: session.person(idea.creatorId)?.name),
                 badge: IdeaText.statusBadge(idea),
                 secondBadge: idea.category.map { Badge(text: $0, style: .category($0)) },
                 isSurprise: idea.visibility == .private,
                 creatorColor: PersonColor.named(session.person(idea.creatorId)?.color ?? "", palette: session.palette),
                 id: "idea-card-\(idea.id.uuidString.lowercased())")
    }
}

enum IdeaText {
    static func shortDate(_ date: Date) -> String { date.formatted(.dateTime.month(.abbreviated).day()) }
    static func dayDate(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }

    static func statusBadge(_ idea: Idea) -> Badge {
        if idea.status == .completed {
            return Badge(text: idea.completedAt.map { "completed \(shortDate($0))" } ?? "completed", style: .lived)
        }
        return Badge(text: idea.scheduledAt.map(dayDate) ?? "No date set", style: .date)
    }

    /// "Added by you", or "Completed Jul 12 · added by Sam".
    static func byline(_ idea: Idea, me: UUID?, name: String?) -> String {
        let who = idea.creatorId == me ? "you" : name ?? "your partner"
        guard idea.status == .completed else { return "Added by \(who)" }
        let done = idea.completedAt.map { "Completed \(shortDate($0))" } ?? "Completed"
        return idea.creatorId == me ? done : "\(done) · added by \(who)"
    }

    /// Solo people don't need to be told they added their own ideas.
    static func addedBy(_ idea: Idea, me: UUID?, paired: Bool, name: String?) -> String {
        guard paired, let name else { return "" }
        return "Added by \(name)"
    }
}
