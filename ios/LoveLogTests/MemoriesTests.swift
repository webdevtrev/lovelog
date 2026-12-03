import Foundation
import Testing
@testable import LoveLog

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct MemoriesTests {
    private func session(_ handle: String) async throws -> SessionStore {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        try await client.auth.signIn(email: "\(handle)@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        return session
    }

    @Test func theTimelineHoldsOnlyDatesIveReviewed() async throws {
        let sam = try await session("sam")
        let store = MemoriesStore()
        await store.refresh(session: sam)
        let ids = Set(try #require(store.state.value).map(\.id))
        #expect(ids.contains(SeedDB.Idea.sunsetHike))
        #expect(!ids.contains(SeedDB.Idea.pottery))            // Sam still owes that review
        #expect(!ids.contains(SeedDB.Idea.caseyCrawl))
        let hike = try #require(store.state.value?.first { $0.id == SeedDB.Idea.sunsetHike })
        #expect(hike.reviews.count == 2 && hike.photos.count == 2)
        #expect(store.total == ids.count && !store.hasMore)
    }

    @Test func pagesAddUpWithoutRepeats() async throws {
        let jordan = try await session("jordan")
        let store = MemoriesStore(pageSize: 1)
        await store.refresh(session: jordan)
        #expect(store.state.value?.count == 1 && store.total == 2 && store.hasMore)
        await store.loadMore(session: jordan)
        #expect(store.state.value?.map(\.id) == [SeedDB.Idea.pottery, SeedDB.Idea.sunsetHike])
        #expect(!store.hasMore)
    }

    @Test func monthsGroupNewestFirst() async throws {
        let jordan = try await session("jordan")
        let store = MemoriesStore()
        await store.refresh(session: jordan)
        var memories = try #require(store.state.value)
        memories[0].idea.completedAt = Date(timeIntervalSince1970: 5_000_000)
        memories[1].idea.completedAt = Date(timeIntervalSince1970: 100)
        #expect(MemoryMonth.group(memories).count == 2)
        memories[0].idea.completedAt = Date(timeIntervalSince1970: 200)
        #expect(MemoryMonth.group(memories).map(\.memories.count) == [2])
    }

    @Test func offlineTabsShowADesignedErrorNotASpinner() async throws {
        let jordan = try await session("jordan")
        let dead = SessionStore(client: Backend.makeClient(url: URL(string: "http://127.0.0.1:9")!, authStorage: MemoryAuthStorage()))
        dead.adopt(try #require(jordan.profile))
        let memories = MemoriesStore()
        await memories.refresh(session: dead)
        guard case .failed = memories.state else { Issue.record("memories: \(memories.state)"); return }
        let review = ReviewStore()
        await review.refresh(session: dead)
        guard case .failed = review.state else { Issue.record("review: \(review.state)"); return }
    }

    @Test func anUnknownCoupleIsNeverTreatedAsSolo() async throws {
        let jordan = try await session("jordan")
        #expect(jordan.isRelationshipKnown && jordan.couple != nil)
        let dead = SessionStore(client: Backend.makeClient(url: URL(string: "http://127.0.0.1:9")!, authStorage: MemoryAuthStorage()))
        dead.adopt(try #require(jordan.profile))
        await dead.refreshRelationship()
        #expect(!dead.isRelationshipKnown && dead.relationshipError != nil)
    }
}
