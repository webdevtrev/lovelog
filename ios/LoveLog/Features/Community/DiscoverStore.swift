import Foundation
import Observation

/// A published date as the feed, the map and the detail screen show it.
struct DiscoverItem: Identifiable, Equatable, Hashable, Sendable {
    var row: DiscoverIdea
    /// nil when the person who shared it can't be read (their account is gone).
    var sharer: Profile?
    var photos: [CommunityPhoto]
    var id: UUID { row.ideaId }
    var sharerName: String? { sharer?.name }

    static func load(_ rows: [DiscoverIdea], session: SessionStore) async throws -> [DiscoverItem] {
        guard !rows.isEmpty else { return [] }
        let sharerIds = Array(Set(rows.compactMap(\.sharedBy)))
        let people = sharerIds.isEmpty ? [] : try await session.apis.profiles.profiles(ids: sharerIds)
        let picks = try await session.apis.community.sharedPhotos(ideaIds: rows.map(\.ideaId))
        let urls = await session.apis.reviews.signedURLs(paths: picks.compactMap { $0.reviewPhotos?.storagePath })
        return rows.map { row in
            DiscoverItem(row: row, sharer: people.first { $0.id == row.sharedBy }, photos: picks.filter { $0.ideaId == row.ideaId }.compactMap { pick in
                pick.reviewPhotos.map { CommunityPhoto(id: $0.id, path: $0.storagePath, url: urls[$0.storagePath]) }
            })
        }
    }
}

struct CommunityPhoto: Identifiable, Equatable, Hashable, Sendable {
    let id: UUID
    let path: String
    var url: URL?
    var asMemoryPhoto: MemoryPhoto { MemoryPhoto(id: id, path: path, authorId: id, url: url) }
}

enum DiscoverSort: String, CaseIterable, Sendable {
    case newest, nearest
    var label: String { self == .newest ? "Newest" : "Nearest" }
}

/// Discover's feed and map share this, so a block disappears from both at once.
@Observable @MainActor
final class DiscoverStore {
    private(set) var state: Loadable<[DiscoverItem]> = .idle
    private(set) var mapItems: [DiscoverItem] = []
    private(set) var categories: [IdeaCategory] = []
    private(set) var hasMore = false
    private(set) var isLoadingMore = false
    private(set) var moreFailed = false
    private(set) var mapFailed = false
    private(set) var isLoadingMap = false
    private(set) var sort = DiscoverSort.newest
    private(set) var category: String?
    private(set) var here: GeoPoint?
    private(set) var removed: Set<UUID> = []
    private(set) var added: Set<UUID> = []
    private(set) var isWorking = false
    private(set) var message: String?
    private var freshness = Freshness()
    private var generation = 0
    let pageSize: Int

    init(pageSize: Int = 20) { self.pageSize = pageSize }

    func clearMessage() { message = nil }
    func item(_ id: UUID) -> DiscoverItem? { (state.value ?? []).first { $0.id == id } ?? mapItems.first { $0.id == id } }

    func refresh(session: SessionStore, force: Bool = false, now: Date = .now) async {
        let version = session.changes.version(.community)
        guard force || freshness.isStale(version: version, now: now) else { return }
        if categories.isEmpty { categories = ((try? await session.apis.profiles.categories()) ?? []).filter(\.isActive) }
        if state.value == nil { state = .loading }
        generation += 1
        let started = generation
        do {
            let page = try await fetch(session: session, offset: 0)
            guard started == generation else { return }
            hasMore = page.rows == pageSize
            moreFailed = false
            state = .loaded(page.items)
            freshness.fetched(version: version, at: now)
        } catch {
            guard started == generation else { return }
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }

    func loadMore(session: SessionStore) async {
        guard let current = state.value, hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        moreFailed = false
        defer { isLoadingMore = false }
        let started = generation
        do {
            let page = try await fetch(session: session, offset: current.count)
            guard started == generation else { return }
            let known = Set(current.map(\.id))
            hasMore = page.rows == pageSize
            state = .loaded(current + page.items.filter { !known.contains($0.id) })
        } catch {
            moreFailed = true
        }
    }

    private func fetch(session: SessionStore, offset: Int) async throws -> (rows: Int, items: [DiscoverItem]) {
        let rows = try await session.apis.community.discover(near: sort == .nearest ? here : nil, category: category,
                                                             limit: pageSize, offset: offset)
        return (rows.count, try await DiscoverItem.load(rows, session: session))
    }

    /// A different filter is a different list: the old one doesn't stay on screen under the new chip.
    func choose(category: String?, session: SessionStore) async {
        guard category != self.category else { return }
        self.category = category
        state = .loading
        await refresh(session: session, force: true)
    }

    /// Nearest needs a point; the caller asks for location only when someone picks it.
    func choose(sort: DiscoverSort, here point: GeoPoint?, session: SessionStore) async {
        if let point { here = point }
        guard sort == .newest || here != nil else { return }
        guard sort != self.sort else { return }
        self.sort = sort
        state = .loading
        await refresh(session: session, force: true)
    }

    func loadMap(near: GeoPoint?, radiusMeters: Double?, session: SessionStore) async {
        mapFailed = false
        isLoadingMap = true
        defer { isLoadingMap = false }
        do {
            let rows = try await session.apis.community.discover(near: near, radiusMeters: radiusMeters, category: category, limit: 100)
            mapItems = try await DiscoverItem.load(rows.filter { $0.location != nil && !removed.contains($0.ideaId) }, session: session)
        } catch {
            mapFailed = true
        }
    }

    func add(_ id: UUID, session: SessionStore) async {
        guard !added.contains(id) else { return }
        await act {
            try await session.apis.community.addToMyPlans(sourceId: id)
            added.insert(id)
            session.changes.invalidate(.plan)
        }
    }

    /// Reports first (a blocked date can no longer be reported), then blocks if asked.
    func report(_ item: DiscoverItem, reason: ReportReason, alsoBlock: Bool, session: SessionStore) async -> Bool {
        guard let me = session.profile?.id else { return false }
        var reported = false
        await act {
            do {
                try await session.apis.community.report(NewReport(ideaId: item.id, reporterId: me, reason: reason, note: nil))
            } catch let error as AppError {
                // Reported before: still honor the block.
                guard alsoBlock, case .conflict = error else { throw error }
            }
            if alsoBlock { try await blockOwners(of: item, session: session) }
            reported = true
        }
        return reported
    }

    func block(_ item: DiscoverItem, session: SessionStore) async -> Bool {
        var blocked = false
        await act { try await blockOwners(of: item, session: session); blocked = true }
        return blocked
    }

    private func blockOwners(of item: DiscoverItem, session: SessionStore) async throws {
        try await session.apis.community.blockOwners(ofIdea: item.id)
        // Gone from both lists before any refetch; the refetch catches their other dates.
        let gone = ((state.value ?? []) + mapItems).filter { $0.id == item.id || ($0.row.sharedBy != nil && $0.row.sharedBy == item.row.sharedBy) }
        removed.formUnion(gone.map(\.id) + [item.id])
        if let list = state.value { state = .loaded(list.filter { !removed.contains($0.id) }) }
        mapItems.removeAll { removed.contains($0.id) }
        session.changes.invalidate(.community)
    }

    private func act(_ operation: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        message = nil
        defer { isWorking = false }
        do { try await operation() } catch { message = CommunityText.message(AppError(error)) }
    }
}
