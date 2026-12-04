import Foundation
import Observation

/// The state of anything a screen fetches.
enum Loadable<Value: Sendable>: Sendable {
    case idle
    case loading
    case loaded(Value)
    case failed(AppError)

    var value: Value? { if case .loaded(let value) = self { value } else { nil } }
}

/// What a mutation can make stale.
enum DataTopic: Sendable, Hashable { case plan, reviews, memories, community }

/// Mutations say what they invalidate; stores compare versions and refetch when next asked to appear.
@Observable @MainActor
final class ChangeLog {
    private var versions: [DataTopic: Int] = [:]

    func invalidate(_ topics: DataTopic...) { for topic in topics { versions[topic, default: 0] += 1 } }
    func version(_ topic: DataTopic) -> Int { versions[topic, default: 0] }
}

/// Fetch-on-appear with 60-second staleness: data is refetched when it's old or something invalidated it.
struct Freshness: Sendable {
    static let lifetime: TimeInterval = 60
    private var fetchedAt: Date?
    private var version = 0

    func isStale(version current: Int, now: Date = .now) -> Bool {
        guard let fetchedAt else { return true }
        return current != version || now.timeIntervalSince(fetchedAt) >= Self.lifetime
    }

    /// `version` is the one read before the fetch started, so a change made during it isn't lost.
    mutating func fetched(version: Int, at date: Date = .now) { self.version = version; fetchedAt = date }
}
