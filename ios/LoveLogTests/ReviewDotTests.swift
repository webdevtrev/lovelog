import Foundation
import Testing
@testable import LoveLog

@MainActor
struct FreshnessTests {
    @Test func dataGoesStaleWithAgeOrInvalidation() {
        var freshness = Freshness()
        let start = Date(timeIntervalSince1970: 1_000)
        #expect(freshness.isStale(version: 0, now: start))
        freshness.fetched(version: 0, at: start)
        #expect(!freshness.isStale(version: 0, now: start.addingTimeInterval(59)))
        #expect(freshness.isStale(version: 0, now: start.addingTimeInterval(60)))
        #expect(freshness.isStale(version: 1, now: start))
    }

    @Test func invalidationOnlyTouchesTheNamedTopics() {
        let changes = ChangeLog()
        changes.invalidate(.plan, .reviews)
        #expect(changes.version(.plan) == 1 && changes.version(.reviews) == 1 && changes.version(.memories) == 0)
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct ReviewDotTests {
    @Test func theDotShowsOnlyWhenAReviewIsOwed() async throws {
        let sam = try await SeedDB.signIn("sam")
        let dot = ReviewDotStore()
        await dot.refresh(sam.apis.reviews, me: sam.userId, changes: ChangeLog())
        #expect(dot.showsDot && dot.pendingCount == 1)

        let jordan = try await SeedDB.signIn("jordan")
        let none = ReviewDotStore()
        await none.refresh(jordan.apis.reviews, me: jordan.userId, changes: ChangeLog())
        #expect(!none.showsDot)
    }

    @Test func anUnreachableServerKeepsTheLastAnswer() async throws {
        let sam = try await SeedDB.signIn("sam")
        let changes = ChangeLog()
        let dot = ReviewDotStore()
        await dot.refresh(sam.apis.reviews, me: sam.userId, changes: changes)
        changes.invalidate(.reviews)
        let dead = Backend.makeClient(url: URL(string: "http://127.0.0.1:9")!, authStorage: MemoryAuthStorage())
        await dot.refresh(ReviewsAPI(client: dead), me: sam.userId, changes: changes)
        #expect(dot.pendingCount == 1)
    }

    @Test func theSessionKnowsTheCoupleAndPhonePartner() async throws {
        for (handle, partner, onPhone) in [("jordan", "Sam", false), ("dana", "Morgan", true)] {
            let client = Backend.makeClient(authStorage: MemoryAuthStorage())
            try await client.auth.signIn(email: "\(handle)@lovelog.test", password: SeedDB.password)
            let session = SessionStore(client: client)
            await session.restore()
            #expect(session.couple != nil)
            #expect(session.partner?.name == partner)
            #expect((session.offlinePartner != nil) == onPhone)
            await session.signOut()
            #expect(session.couple == nil && session.partner == nil)
        }
    }
}
