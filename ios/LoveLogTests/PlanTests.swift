import Foundation
import Testing
@testable import LoveLog

private func idea(_ title: String, status: IdeaStatus = .idea, scheduled: TimeInterval? = nil, completed: TimeInterval? = nil, created: TimeInterval = 0) -> Idea {
    Idea(id: UUID(), creatorId: UUID(), coupleId: nil, title: title, description: nil, category: nil, placeName: nil, address: nil,
         location: nil, status: status, scheduledAt: scheduled.map(Date.init(timeIntervalSince1970:)),
         completedAt: completed.map(Date.init(timeIntervalSince1970:)), completedBy: nil, visibility: .shared, sharedAt: nil,
         sharedBy: nil, originIdeaId: nil, hiddenAt: nil, hiddenReason: nil,
         createdAt: Date(timeIntervalSince1970: created), updatedAt: Date(timeIntervalSince1970: created))
}

struct PlanGroupTests {
    @Test func scheduledFirstThenNewestAndLivedByCompletion() {
        let groups = PlanGroups([
            idea("old unscheduled", created: 1), idea("later", scheduled: 900), idea("new unscheduled", created: 2),
            idea("sooner", scheduled: 100), idea("lived long ago", status: .completed, completed: 10),
            idea("lived lately", status: .completed, completed: 20),
        ])
        #expect(groups.upcoming.map(\.title) == ["sooner", "later", "new unscheduled", "old unscheduled"])
        #expect(groups.lived.map(\.title) == ["lived lately", "lived long ago"])
    }

    @Test func soloCardsDoNotSayWhoAddedThem() {
        let item = idea("x")
        #expect(IdeaText.addedBy(item, me: item.creatorId, paired: false, name: "Riley") == "")
        #expect(IdeaText.addedBy(item, me: UUID(), paired: true, name: "Sam") == "Added by Sam")
    }
}

@MainActor
struct IdeaEditorRuleTests {
    @Test func aTitleIsAllItTakes() {
        let store = IdeaEditorStore()
        #expect(!store.canSave)
        store.title = "  "
        #expect(!store.canSave)
        store.title = " Picnic "
        #expect(store.canSave)
        let me = UUID(), couple = UUID()
        let new = store.newIdea(creator: me, couple: couple)
        #expect(new.title == "Picnic" && new.coupleId == couple && new.scheduledAt == nil && new.description == nil)
        #expect(store.newIdea(creator: me, couple: nil).coupleId == nil)
    }

    @Test func aSurpriseNeedsSomeoneToSurprise() {
        let store = IdeaEditorStore()
        store.title = "Weekend away"
        #expect(store.newIdea(creator: UUID(), couple: UUID()).visibility == .shared)
        store.isSurprise = true
        #expect(store.newIdea(creator: UUID(), couple: UUID()).visibility == .private)
        #expect(store.newIdea(creator: UUID(), couple: nil).visibility == .shared)
    }

    @Test func clearingAFieldWritesNull() throws {
        let data = try JSONEncoder().encode(IdeaEdit(title: "T"))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object.count == 7)
        #expect(object["scheduledAt"] is NSNull && object["location"] is NSNull)
    }

    @Test func aBlankTypedPlaceIsNoPlace() {
        #expect(PickedPlace.typed("   ") == nil)
        #expect(PickedPlace.typed(" The pier ")?.name == "The pier")
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct PlanDatabaseTests {
    private func session(_ handle: String) async throws -> SessionStore {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        try await client.auth.signIn(email: "\(handle)@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        return session
    }

    @Test func planHoldsOnlyMyOwnAndMyCouplesIdeas() async throws {
        let jordan = try await session("jordan")
        let store = PlanStore()
        await store.refresh(api: jordan.apis.ideas, me: try #require(jordan.profile?.id), couple: jordan.couple?.id, changes: jordan.changes)
        let ids = Set(try #require(store.state.value).map(\.id))
        #expect(ids.isSuperset(of: [SeedDB.Idea.pastaDinner, SeedDB.Idea.kayak, SeedDB.Idea.sunsetHike]))
        #expect(!ids.contains(SeedDB.Idea.caseyCrawl))          // readable because published, but not mine
        #expect(!ids.contains(SeedDB.Idea.rileyMarket))
    }

    @Test func onlyAPartnerWithTheirOwnAccountCanBeSurprised() async throws {
        #expect(try await session("jordan").surprisePartner?.id == SeedDB.Person.sam)
        #expect(try await session("riley").surprisePartner == nil)          // solo
        #expect(try await session("dana").surprisePartner == nil)           // Morgan lives on Dana's phone
    }

    @Test func aSurpriseStaysHiddenUntilRevealed() async throws {
        let jordan = try await session("jordan"), sam = try await session("sam")
        let editor = IdeaEditorStore()
        editor.title = "Surprise test"
        editor.isSurprise = true
        let saved = try #require(await editor.save(session: jordan))
        #expect(saved.visibility == .private)
        await #expect(throws: (any Error).self) { try await sam.apis.ideas.idea(id: saved.id) }

        let detail = IdeaDetailStore(idea: saved)
        await detail.reveal(session: jordan)
        #expect(detail.error == nil && detail.idea.visibility == .shared)
        #expect(try await sam.apis.ideas.idea(id: saved.id).title == "Surprise test")

        await detail.delete(session: jordan)
        #expect(detail.isDeleted)
    }

    @Test func savingAnIdeaPutsItInTheRightPlanAndEditingCanClearFields() async throws {
        for (handle, paired) in [("riley", false), ("jordan", true)] {
            let session = try await session(handle)
            let store = IdeaEditorStore()
            store.title = "Plan test \(handle)"
            store.place = PickedPlace(name: "Pier", address: "1 Water St", location: GeoPoint(latitude: 45.5, longitude: -122.6))
            store.hasDate = true
            store.category = "playful"
            let saved = try #require(await store.save(session: session))
            #expect((saved.coupleId != nil) == paired)
            #expect(saved.location == store.place?.location && saved.scheduledAt != nil)
            #expect(session.changes.version(.plan) > 0)

            let editor = IdeaEditorStore(editing: saved)
            editor.place = nil
            editor.hasDate = false
            editor.category = nil
            let edited = try #require(await editor.save(session: session))
            #expect(edited.placeName == nil && edited.location == nil && edited.scheduledAt == nil && edited.category == nil)
            try await session.apis.ideas.delete(id: saved.id)
        }
    }

    @Test func anOfflinePlanShowsAnErrorAndKeepsWhatItHad() async throws {
        let dead = IdeasAPI(client: Backend.makeClient(url: URL(string: "http://127.0.0.1:9")!, authStorage: MemoryAuthStorage()))
        let empty = PlanStore()
        await empty.refresh(api: dead, me: UUID(), couple: nil, changes: ChangeLog())
        guard case .failed(let error) = empty.state else { Issue.record("expected failed"); return }
        #expect(error.isNetwork)

        let riley = try await session("riley")
        let store = PlanStore()
        let me = try #require(riley.profile?.id)
        await store.refresh(api: riley.apis.ideas, me: me, couple: nil, changes: riley.changes)
        await store.refresh(api: dead, me: me, couple: nil, changes: riley.changes, force: true)
        #expect(store.state.value?.isEmpty == false)
    }
}
