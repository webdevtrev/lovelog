import SwiftUI

struct ReviewView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = ReviewStore()
    @State private var reviewing: ReviewItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Review").font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    if let items = store.state.value {
                        Text(ReviewText.waiting(items.count)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    }
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
            }
            .background(Palette.paper)
            .refreshable { await store.refresh(session: session, force: true) }
            .toolbar(.hidden, for: .navigationBar)
        }
        .accessibilityIdentifier("tab-review")
        .task(id: TaskKey(version: session.changes.version(.reviews), partner: session.partner?.id)) { await store.refresh(session: session) }
        .sheet(item: $reviewing) { item in
            ReviewComposerView(idea: item.idea, actingAs: item.reviewer == session.profile?.id ? nil : session.offlinePartner)
        }
    }

    private struct TaskKey: Equatable { let version: Int; let partner: UUID? }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .idle, .loading:
            SkeletonList(id: "review-loading")
        case .failed(let error):
            ErrorState(error: error, retry: { Task { await store.refresh(session: session, force: true) } }, id: "review-error")
        case .loaded(let items):
            if items.isEmpty {
                EmptyState(title: "Nothing to review",
                           message: "Once you complete a planned date, it'll show up here for you to reflect on.", id: "review-empty")
            } else {
                ForEach(items) { item in
                    let idea = item.idea
                    Button { reviewing = item } label: {
                        IdeaCard(title: idea.title,
                                 meta: meta(item),
                                 badge: Badge(text: "needs review", style: .needsReview),
                                 creatorColor: PersonColor.named(session.person(idea.creatorId)?.color ?? "", palette: session.palette),
                                 id: "review-card-\(idea.id.uuidString.lowercased())")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func meta(_ item: ReviewItem) -> String {
        let idea = item.idea
        if item.reviewer != session.profile?.id, let theirs = session.offlinePartner {
            return "\(ReviewText.cardLine(idea, partnerName: nil, partnerReviewed: nil)) · \(theirs.name)'s turn"
        }
        let partner = idea.coupleId != nil && idea.coupleId == session.couple?.id ? session.partner : nil
        let reviewed = partner.flatMap { partner in store.reviewers.map { $0[idea.id]?.contains(partner.id) == true } }
        return ReviewText.cardLine(idea, partnerName: partner?.name, partnerReviewed: reviewed)
    }
}
