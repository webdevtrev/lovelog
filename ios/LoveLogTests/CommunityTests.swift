import Foundation
import MapKit
import Supabase
import Testing
@testable import LoveLog

@MainActor
private func newPerson(_ name: String) async throws -> SessionStore {
    let tag = UUID().uuidString.prefix(8).lowercased()
    let client = Backend.makeClient(authStorage: MemoryAuthStorage())
    _ = try await client.auth.signUp(email: "com-\(tag)@lovelog.test", password: SeedDB.password)
    let session = SessionStore(client: client)
    await session.restore()
    let profile = try await session.apis.profiles.createProfile(
        authUserId: try #require(client.auth.currentUser?.id), name: name, handle: "c\(tag)", onboardingStep: .done)
    session.adopt(profile)
    await session.refresh()
    return session
}

@MainActor
private func lived(_ session: SessionStore, _ title: String, category: String) async throws -> Idea {
    let me = try #require(session.profile?.id)
    let idea = try await session.apis.ideas.create(NewIdea(creatorId: me, title: title, category: category))
    try await session.apis.ideas.complete(id: idea.id)
    return try await session.apis.ideas.idea(id: idea.id)
}

struct CommunityRuleTests {
    @MainActor @Test func onlyMyPhotosAreTickedAndAPartnersNeedPermission() {
        let me = UUID(), partner = UUID()
        let mine = MemoryPhoto(id: UUID(), path: "a", authorId: me, url: nil)
        let theirs = MemoryPhoto(id: UUID(), path: "b", authorId: partner, url: nil)
        var cleared = theirs
        cleared.shareable = true
        #expect(PublishStore.canPick(mine, me: me, phonePartner: nil))
        #expect(!PublishStore.canPick(theirs, me: me, phonePartner: nil))
        #expect(PublishStore.canPick(theirs, me: me, phonePartner: partner))
        #expect(PublishStore.canPick(cleared, me: me, phonePartner: nil))
        let store = PublishStore()
        store.preselect([mine, cleared], me: me)
        #expect(store.picked == [mine.id])
    }

    @Test func refusalsReadKindly() {
        #expect(CommunityText.message(.conflict(message: "publishing is turned off for this account")).contains("turned off"))
        #expect(CommunityText.message(.conflict(message: "this date was removed from the community")).contains("removed"))
        #expect(CommunityText.message(.conflict(message: #"duplicate key value violates unique constraint "x""#)).contains("already reported"))
    }

    @Test func theSearchRadiusReachesTheCorners() {
        let region = MKCoordinateRegion(center: .init(latitude: 0, longitude: 0), span: .init(latitudeDelta: 2, longitudeDelta: 2))
        #expect(abs(DiscoverMapView.radius(of: region) - 157_430) < 500)
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct CommunityFlowTests {
    @Test func publishFindCopyAndTakeBack() async throws {
        let author = try await newPerson("Pat"), reader = try await newPerson("Quin")
        let idea = try await lived(author, "Lantern walk", category: "outdoors")
        let publishing = PublishStore()
        #expect(await publishing.publish(idea, photos: [], session: author), "\(publishing.message ?? "")")

        let feed = DiscoverStore(pageSize: 100)
        await feed.refresh(session: reader)
        let item = try #require(feed.state.value?.first { $0.id == idea.id })
        #expect(item.sharerName == "Pat")
        await feed.choose(category: "dinner", session: reader)
        #expect(feed.state.value?.contains { $0.id == idea.id } == false)
        await feed.choose(category: "outdoors", session: reader)
        #expect(feed.state.value?.contains { $0.id == idea.id } == true)

        let own = DiscoverStore(pageSize: 100)
        await own.refresh(session: author)
        #expect(own.state.value?.contains { $0.id == idea.id } == false)     // not "other couples'"

        let before = reader.changes.version(.plan)
        await feed.add(idea.id, session: reader)
        await feed.add(idea.id, session: reader)                              // a second tap does nothing
        let mine = try await reader.apis.ideas.plan(me: try #require(reader.profile?.id), couple: nil)
        #expect(mine.filter { $0.originIdeaId == idea.id }.count == 1 && reader.changes.version(.plan) > before)

        let published = try await author.apis.ideas.idea(id: idea.id)
        await publishing.loadStats(published, session: author)
        #expect(publishing.stats?.addedCount == 1)
        #expect(await publishing.unpublish(published, session: author))
        await feed.refresh(session: reader, force: true)
        #expect(feed.state.value?.contains { $0.id == idea.id } == false)
    }

    @Test func blockingRemovesEverythingFromThatPersonAtOnce() async throws {
        let author = try await newPerson("Rae"), reader = try await newPerson("Sol")
        let one = try await lived(author, "First", category: "culture")
        let two = try await lived(author, "Second", category: "culture")
        for idea in [one, two] { #expect(await PublishStore().publish(idea, photos: [], session: author)) }
        let feed = DiscoverStore(pageSize: 100)
        await feed.refresh(session: reader)
        let item = try #require(feed.state.value?.first { $0.id == one.id })
        #expect(await feed.report(item, reason: .spam, alsoBlock: false, session: reader))
        #expect(await feed.report(item, reason: .spam, alsoBlock: false, session: reader) == false)
        #expect(feed.message?.contains("already reported") == true)
        #expect(await feed.report(item, reason: .spam, alsoBlock: true, session: reader))   // a repeat still blocks
        #expect(feed.state.value?.contains { [one.id, two.id].contains($0.id) } == false)
        await feed.refresh(session: reader, force: true)
        #expect(feed.state.value?.contains { [one.id, two.id].contains($0.id) } == false)
        for idea in [one, two] { #expect(await PublishStore().unpublish(idea, session: author)) }
    }
}
