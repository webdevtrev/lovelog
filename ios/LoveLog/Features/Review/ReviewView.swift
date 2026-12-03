import SwiftUI

struct ReviewView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = ReviewStore()
    @State private var reviewing: Idea?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Review").font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    if let ideas = store.state.value {
                        Text(ReviewText.waiting(ideas.count)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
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
        .task(id: session.changes.version(.reviews)) { await store.refresh(session: session) }
        .sheet(item: $reviewing) { ReviewComposerView(idea: $0) }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .idle, .loading:
            SkeletonList(id: "review-loading")
        case .failed(let error):
            ErrorState(error: error, retry: { Task { await store.refresh(session: session, force: true) } }, id: "review-error")
        case .loaded(let ideas):
            if ideas.isEmpty {
                EmptyState(title: "Nothing to review",
                           message: "Once you complete a planned date, it'll show up here for you to reflect on.", id: "review-empty")
            } else {
                ForEach(ideas) { idea in
                    Button { reviewing = idea } label: {
                        IdeaCard(title: idea.title,
                                 meta: meta(idea),
                                 badge: Badge(text: "needs review", style: .needsReview),
                                 creatorColor: PersonColor.named(session.person(idea.creatorId)?.color ?? "", palette: session.palette),
                                 id: "review-card-\(idea.id.uuidString.lowercased())")
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func meta(_ idea: Idea) -> String {
        let partner = idea.coupleId != nil && idea.coupleId == session.couple?.id ? session.partner : nil
        let reviewed = partner.flatMap { partner in store.reviewers.map { $0[idea.id]?.contains(partner.id) == true } }
        return ReviewText.cardLine(idea, partnerName: partner?.name, partnerReviewed: reviewed)
    }
}
