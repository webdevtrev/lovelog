import Foundation
import Observation

/// Drives the quiet gold dot on the Review tab from `pending_reviews`. A failed fetch keeps the last answer:
/// the dot is never worth an error message.
@Observable @MainActor
final class ReviewDotStore {
    private(set) var pendingCount = 0
    private var freshness = Freshness()
    var showsDot: Bool { pendingCount > 0 }

    /// Counts only what I owe, matching the Review list. (Phase 3 adds the partner on this phone to both.)
    func refresh(_ api: ReviewsAPI, me: UUID, changes: ChangeLog, force: Bool = false, now: Date = .now) async {
        let version = changes.version(.reviews)
        guard force || freshness.isStale(version: version, now: now) else { return }
        guard let rows = try? await api.pending() else { return }
        pendingCount = rows.count { $0.reviewerId == me }
        freshness.fetched(version: version, at: now)
    }
}
