import Foundation
import Observation

/// Whose turn it is, per date. Mine comes first: the partner on this phone only gets a turn once I've saved
/// my own, so their review can't be on this phone for me to see before I've written mine.
enum ReviewQueue {
    static func turns(_ rows: [PendingReview], me: UUID, phonePartner: UUID?) -> [UUID: UUID] {
        var turns: [UUID: UUID] = [:]
        for row in rows where row.reviewerId == phonePartner { turns[row.ideaId] = row.reviewerId }
        for row in rows where row.reviewerId == me { turns[row.ideaId] = me }
        return turns
    }
}

struct ReviewItem: Identifiable, Equatable, Sendable {
    var idea: Idea
    /// Me, or the partner on this phone.
    var reviewer: UUID
    var id: UUID { idea.id }
}

/// The Review tab: dates still owed a review by me or the partner on this phone.
@Observable @MainActor
final class ReviewStore {
    private(set) var state: Loadable<[ReviewItem]> = .idle
    private var freshness = Freshness()
    /// Who has reviewed each listed date. nil when that couldn't be asked, so nothing is claimed either way.
    private(set) var reviewers: [UUID: Set<UUID>]?

    func refresh(session: SessionStore, force: Bool = false, now: Date = .now) async {
        let version = session.changes.version(.reviews)
        guard let me = session.profile?.id, force || freshness.isStale(version: version, now: now) else { return }
        if state.value == nil { state = .loading }
        do {
            let turns = ReviewQueue.turns(try await session.apis.reviews.pending(), me: me, phonePartner: session.offlinePartner?.id)
            let ideas = turns.isEmpty ? [] : try await session.apis.ideas.ideas(ids: Array(turns.keys))
            if ideas.isEmpty {
                reviewers = [:]
            } else {
                let markers = try? await session.apis.reviews.reviewedBy(ideaIds: ideas.map(\.id))
                reviewers = markers.map { Dictionary(grouping: $0, by: \.ideaId).mapValues { Set($0.map(\.authorId)) } }
            }
            state = .loaded(ideas.sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
                .map { ReviewItem(idea: $0, reviewer: turns[$0.id] ?? me) })
            freshness.fetched(version: version, at: now)
        } catch {
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }
}
