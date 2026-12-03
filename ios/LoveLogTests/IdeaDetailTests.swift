import Foundation
import Testing
@testable import LoveLog

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct IdeaDetailTests {
    private func session(_ handle: String) async throws -> SessionStore {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        try await client.auth.signIn(email: "\(handle)@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        return session
    }

    @Test func weDidThisCompletesAndMarksEverythingStale() async throws {
        let riley = try await session("riley")
        let created = try await riley.apis.ideas.create(NewIdea(creatorId: try #require(riley.profile?.id), title: "Detail test",
                                                                scheduledAt: Date().addingTimeInterval(3600)))
        let entry = try #require(CalendarEntry(created))
        #expect(entry.end.timeIntervalSince(entry.start) == CalendarEntry.length && entry.location == nil)

        let store = IdeaDetailStore(idea: created)
        let yesterday = Date().addingTimeInterval(-86_400)
        await store.complete(at: yesterday, session: riley)
        #expect(store.error == nil && store.idea.status == .completed)
        #expect(abs((store.idea.completedAt ?? .distantPast).timeIntervalSince(yesterday)) < 1)
        #expect(store.reviews.value?.isEmpty == true)
        #expect(riley.changes.version(.reviews) == 1 && riley.changes.version(.plan) == 1)
        #expect(try await riley.apis.reviews.pending().contains { $0.ideaId == created.id })

        await store.delete(session: riley)
        #expect(store.isDeleted)
    }

    @Test func publishedMemoriesCannotBeDeletedAndStrangersCannotEdit() async throws {
        let jordan = try await session("jordan")
        let hike = try await jordan.apis.ideas.idea(id: SeedDB.Idea.sunsetHike)
        let store = IdeaDetailStore(idea: hike)
        let me = jordan.profile?.id, couple = jordan.couple?.id
        #expect(store.canEdit(me: me, couple: couple) && !store.canDelete(me: me, couple: couple))
        #expect(!store.canEdit(me: me, couple: nil))                  // unpaired: the archive is read-only
        await store.load(session: jordan)
        #expect(store.reviews.value?.count == 2)
    }

    @Test func aPartnersReviewStaysHiddenOnDetail() async throws {
        let sam = try await session("sam")
        let store = IdeaDetailStore(idea: try await sam.apis.ideas.idea(id: SeedDB.Idea.pottery))
        await store.load(session: sam)
        #expect(store.reviews.value?.isEmpty == true)
    }
}
