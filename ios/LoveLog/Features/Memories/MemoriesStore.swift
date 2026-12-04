import Foundation
import Observation

struct MemoryPhoto: Identifiable, Equatable, Sendable {
    let id: UUID
    let path: String
    let authorId: UUID
    /// nil when it couldn't be signed (offline, or the file is gone); a placeholder shows instead.
    var url: URL?
    /// The author allows a partner to publish it.
    var shareable = false
}

/// A lived date I've reviewed, with whatever I'm allowed to see of it.
struct Memory: Identifiable, Equatable, Sendable {
    var idea: Idea
    var reviews: [Review]
    var photos: [MemoryPhoto]
    var id: UUID { idea.id }
    var date: Date { idea.completedAt ?? idea.createdAt }

    static func load(_ ideas: [Idea], api: ReviewsAPI, me: UUID? = nil, phonePartner: UUID? = nil) async throws -> [Memory] {
        guard !ideas.isEmpty else { return [] }
        let readable = try await api.reviews(ideaIds: ideas.map(\.id))
        let reviews = ideas.flatMap { idea in
            ReviewText.visible(readable.filter { $0.ideaId == idea.id }, me: me, phonePartner: phonePartner)
        }
        let rows = reviews.isEmpty ? [] : try await api.photos(reviewIds: reviews.map(\.id))
        let urls = await api.signedURLs(paths: rows.map(\.storagePath))
        let byReview = Dictionary(uniqueKeysWithValues: reviews.map { ($0.id, $0) })
        let photos: [(UUID, MemoryPhoto)] = rows.compactMap { row in
            byReview[row.reviewId].map {
                ($0.ideaId, MemoryPhoto(id: row.id, path: row.storagePath, authorId: $0.authorId, url: urls[row.storagePath], shareable: row.shareable))
            }
        }
        return ideas.map { idea in
            Memory(idea: idea, reviews: reviews.filter { $0.ideaId == idea.id }, photos: photos.filter { $0.0 == idea.id }.map(\.1))
        }
    }
}

struct MemoryMonth: Identifiable, Equatable, Sendable {
    let id: Date
    var memories: [Memory]

    /// Newest first; assumes the memories already are.
    static func group(_ memories: [Memory], calendar: Calendar = .current) -> [MemoryMonth] {
        memories.reduce(into: []) { months, memory in
            let start = calendar.dateInterval(of: .month, for: memory.date)?.start ?? memory.date
            if months.last?.id == start { months[months.count - 1].memories.append(memory) }
            else { months.append(MemoryMonth(id: start, memories: [memory])) }
        }
    }
}

@Observable @MainActor
final class MemoriesStore {
    private(set) var state: Loadable<[Memory]> = .idle
    private(set) var total = 0
    private(set) var isLoadingMore = false
    private(set) var moreFailed = false
    private var freshness = Freshness()
    /// Bumped by every reload, so a page that was in flight during one is dropped.
    private var generation = 0
    let pageSize: Int

    init(pageSize: Int = 20) { self.pageSize = pageSize }

    var hasMore: Bool { (state.value?.count ?? 0) < total }

    func refresh(session: SessionStore, force: Bool = false, now: Date = .now) async {
        let version = session.changes.version(.memories)
        guard let me = session.profile?.id, force || freshness.isStale(version: version, now: now) else { return }
        if state.value == nil { state = .loading }
        do {
            let page = try await session.apis.ideas.memories(me: me, couple: session.couple?.id, offset: 0, limit: pageSize)
            let memories = try await Memory.load(page.ideas, api: session.apis.reviews, me: me, phonePartner: session.offlinePartner?.id)
            generation += 1
            total = page.total
            moreFailed = false
            state = .loaded(memories)
            freshness.fetched(version: version, at: now)
        } catch {
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }

    func loadMore(session: SessionStore) async {
        guard let me = session.profile?.id, let current = state.value, hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        moreFailed = false
        defer { isLoadingMore = false }
        let started = generation
        do {
            let page = try await session.apis.ideas.memories(me: me, couple: session.couple?.id, offset: current.count, limit: pageSize)
            let next = try await Memory.load(page.ideas, api: session.apis.reviews, me: me, phonePartner: session.offlinePartner?.id)
            guard started == generation else { return }
            let known = Set(current.map(\.id))
            total = next.isEmpty ? current.count : page.total
            state = .loaded(current + next.filter { !known.contains($0.id) })
        } catch {
            moreFailed = true
        }
    }
}
