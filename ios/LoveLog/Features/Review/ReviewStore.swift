import Foundation
import Observation

/// The Review tab: dates I still owe a review. The partner on this phone gets their hand-off in Phase 3.
@Observable @MainActor
final class ReviewStore {
    private(set) var state: Loadable<[Idea]> = .idle
    private var freshness = Freshness()

    func refresh(session: SessionStore, force: Bool = false, now: Date = .now) async {
        let version = session.changes.version(.reviews)
        guard let me = session.profile?.id, force || freshness.isStale(version: version, now: now) else { return }
        if state.value == nil { state = .loading }
        do {
            let rows = try await session.apis.reviews.pending().filter { $0.reviewerId == me }
            let ideas = rows.isEmpty ? [] : try await session.apis.ideas.ideas(ids: rows.map(\.ideaId))
            state = .loaded(ideas.sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) })
            freshness.fetched(version: version, at: now)
        } catch {
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }
}
