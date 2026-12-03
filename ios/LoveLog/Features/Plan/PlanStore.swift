import Foundation
import Observation

struct PlanGroups: Equatable, Sendable {
    var upcoming: [Idea] = []
    var lived: [Idea] = []
    var isEmpty: Bool { upcoming.isEmpty && lived.isEmpty }

    /// Upcoming: scheduled ones first (soonest first), then the rest newest first. Lived: most recent first.
    init(_ ideas: [Idea]) {
        let planned = ideas.filter { $0.status == .idea }
        upcoming = planned.filter { $0.scheduledAt != nil }.sorted { $0.scheduledAt! < $1.scheduledAt! }
            + planned.filter { $0.scheduledAt == nil }.sorted { $0.createdAt > $1.createdAt }
        lived = ideas.filter { $0.status == .completed }
            .sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
    }
}

@Observable @MainActor
final class PlanStore {
    private(set) var state: Loadable<[Idea]> = .idle
    private var freshness = Freshness()

    var groups: PlanGroups { PlanGroups(state.value ?? []) }

    /// Fetches when stale or forced. Once something is on screen, a failed refresh keeps it there.
    func refresh(api: IdeasAPI, me: UUID, couple: UUID?, changes: ChangeLog, force: Bool = false, now: Date = .now) async {
        let version = changes.version(.plan)
        guard force || freshness.isStale(version: version, now: now) else { return }
        if state.value == nil { state = .loading }
        do {
            state = .loaded(try await api.plan(me: me, couple: couple))
            freshness.fetched(version: version, at: now)
        } catch {
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }
}
