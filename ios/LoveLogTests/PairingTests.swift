import Foundation
import Supabase
import Testing
@testable import LoveLog

/// A brand-new onboarded person, so pairing tests never touch the seeded couples.
@MainActor
private func newPerson(_ name: String) async throws -> SessionStore {
    let tag = UUID().uuidString.prefix(8).lowercased()
    let client = Backend.makeClient(authStorage: MemoryAuthStorage())
    _ = try await client.auth.signUp(email: "pair-\(tag)@lovelog.test", password: SeedDB.password)
    let session = SessionStore(client: client)
    await session.restore()
    let profile = try await session.apis.profiles.createProfile(
        authUserId: try #require(client.auth.currentUser?.id), name: name, handle: "p\(tag)", onboardingStep: .done)
    session.adopt(profile)
    await session.refresh()
    return session
}

@MainActor
private func request(from inviter: SessionStore, to invitee: SessionStore, claiming: UUID? = nil) async throws -> PairRequest {
    let sender = UsStore()
    #expect(await sender.send(to: try #require(invitee.profile?.id), claiming: claiming, session: inviter), "\(sender.message ?? "")")
    let inbox = UsStore()
    await inbox.load(session: invitee)
    return try #require(inbox.state.value?.incoming.first)
}

struct PairingRuleTests {
    @Test func myTurnComesBeforeThePhonePartners() {
        let me = UUID(), partner = UUID(), idea = UUID(), other = UUID()
        let rows = [PendingReview(ideaId: idea, reviewerId: partner, completedAt: nil), PendingReview(ideaId: idea, reviewerId: me, completedAt: nil),
                    PendingReview(ideaId: other, reviewerId: partner, completedAt: nil)]
        #expect(ReviewQueue.turns(rows, me: me, phonePartner: partner) == [idea: me, other: partner])
        #expect(ReviewQueue.turns(rows, me: me, phonePartner: nil) == [idea: me])
    }

    @Test func daysStayTheSameDayEverywhere() throws {
        let day = try #require(DateParsing.parse("2023-02-14"))
        #expect(DayDate.string(day) == "2023-02-14")
        #expect(DayDate.long(day).contains("14"))
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = try #require(TimeZone(identifier: "Asia/Tokyo"))
        let lateEvening = try #require(tokyo.date(from: DateComponents(year: 2026, month: 3, day: 1, hour: 1)))
        #expect(DayDate.string(DayDate.today(now: lateEvening, local: tokyo)) == "2026-03-01")
        #expect(PairingText.together(since: day, now: try #require(DateParsing.parse("2025-03-01"))) == "2 yr")
    }

    @Test func databaseMessagesBecomeFriendlyOnes() {
        #expect(PairingText.message(.conflict(message: "recipient already paired")).contains("already paired"))
        #expect(PairingText.message(.conflict(message: "recipient already paired"), handle: "sam") == "@sam is already paired.")
        #expect(PairingText.message(.network).contains("offline"))
    }

    @Test func shareIsOfferedOncePerCouple() throws {
        let defaults = try #require(UserDefaults(suiteName: "share-\(UUID().uuidString)"))
        let couple = UUID()
        #expect(!ShareOffer.wasMade(couple, defaults: defaults))
        ShareOffer.record(couple, defaults: defaults)
        #expect(ShareOffer.wasMade(couple, defaults: defaults))
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct PairingFlowTests {
    @Test func aClashIsResolvedForWhoeverDidNotKeepTheirColor() async throws {
        for keep in [false, true] {
            let ana = try await newPerson("Ana"), ben = try await newPerson("Ben")
            let incoming = try await request(from: ana, to: ben)
            #expect(incoming.other.name == "Ana" && !incoming.isClaim)
            #expect(await UsStore().respond(incoming, accept: true, keepMyColor: keep, session: ben))
            await ana.refresh()
            #expect(ben.partner?.name == "Ana" && ana.partner?.name == "Ben")
            #expect(ana.profile?.color != ben.profile?.color)
            #expect(ben.profile?.color == (keep ? "rose" : "teal"))
            #expect(ana.partner?.color == ben.profile?.color)
        }
    }

    @Test func requestsCanBeCancelledAndDeclined() async throws {
        let ana = try await newPerson("Ana"), ben = try await newPerson("Ben")
        let first = try await request(from: ana, to: ben)
        let outbox = UsStore()
        await outbox.load(session: ana)
        #expect(await outbox.cancel(try #require(outbox.state.value?.outgoing.first), session: ana))
        #expect(outbox.state.value?.outgoing.isEmpty == true)
        let late = UsStore()
        #expect(await late.respond(first, accept: true, session: ben) == false)
        #expect(late.message == "That request is no longer waiting.")

        let second = try await request(from: ana, to: ben)
        #expect(await UsStore().respond(second, accept: false, session: ben))
        #expect(ben.couple == nil)
    }

    @Test func onlyPickedIdeasAreShared() async throws {
        let ana = try await newPerson("Ana"), ben = try await newPerson("Ben")
        let me = try #require(ana.profile?.id)
        let keep = try await ana.apis.ideas.create(NewIdea(creatorId: me, title: "Just mine"))
        let give = try await ana.apis.ideas.create(NewIdea(creatorId: me, title: "For us"))
        #expect(await UsStore().respond(try await request(from: ana, to: ben), accept: true, session: ben))
        await ana.refresh()
        let share = ShareIdeasStore()
        await share.load(session: ana)
        #expect(share.picked.isEmpty && share.ideas.value?.count == 2)
        share.picked = [give.id]
        #expect(await share.share(session: ana))
        #expect(share.ideas.value?.map(\.id) == [keep.id])
        let theirs = try await ben.apis.ideas.plan(me: try #require(ben.profile?.id), couple: ben.couple?.id)
        #expect(theirs.map(\.id) == [give.id])
    }

    @Test func aPhonePartnerReviewsAfterMeAndLaterClaimsEverything() async throws {
        let riley = try await newPerson("Riley")
        let us = UsStore()
        #expect(await us.addOnThisPhone(name: " Morgan ", swapColors: true, session: riley))
        let morgan = try #require(riley.offlinePartner)
        #expect(morgan.name == "Morgan" && morgan.color == "rose" && riley.profile?.color == "teal")
        #expect(await us.editPhonePartner(name: "Mo", swapColors: false, session: riley))
        #expect(riley.partner?.name == "Mo")

        let me = try #require(riley.profile?.id)
        let idea = try await riley.apis.ideas.create(NewIdea(creatorId: me, coupleId: riley.couple?.id, title: "Gallery"))
        try await riley.apis.ideas.complete(id: idea.id)
        riley.changes.invalidate(.reviews)
        let list = ReviewStore()
        await list.refresh(session: riley)
        #expect(list.state.value?.map(\.reviewer) == [me])

        let mine = ReviewComposerStore(idea: idea)
        mine.rating = 5
        await mine.save(session: riley)
        await list.refresh(session: riley)
        #expect(list.state.value?.map(\.reviewer) == [morgan.id])
        let dot = ReviewDotStore()
        await dot.refresh(riley.apis.reviews, me: me, phonePartner: morgan.id, changes: riley.changes)
        #expect(dot.pendingCount == 1)

        let theirs = ReviewComposerStore(idea: idea)
        theirs.rating = 3
        theirs.text = "Loved the quiet room."
        await theirs.save(session: riley, author: morgan.id)
        #expect(theirs.isFinished && theirs.saved?.authorId == morgan.id && theirs.saved?.enteredById == me)

        let real = try await newPerson("Morgan")
        let claim = try await request(from: riley, to: real, claiming: morgan.id)
        #expect(claim.isClaim)
        let before = riley.changes.version(.plan)
        #expect(await UsStore().respond(claim, accept: true, session: real))
        await riley.refresh()
        #expect(riley.partner?.id == real.profile?.id && riley.offlinePartner == nil)
        #expect(riley.changes.version(.plan) > before)              // same couple, new partner: cards refetch
        let moved = try await real.apis.reviews.reviews(ideaIds: [idea.id]).first { $0.authorId == real.profile?.id }
        #expect(moved?.body == "Loved the quiet room." && moved?.wasWrittenOnAnotherPhone == true)
        #expect(ReviewText.writtenOn(try #require(moved), session: real) == "Written on Riley's phone")
    }

    @Test func someoneCanAskToBeThePhonePartnerAndTheManagerConfirms() async throws {
        let dana = try await newPerson("Dana"), morgan = try await newPerson("Morgan")
        let us = UsStore()
        #expect(await us.addOnThisPhone(name: "Mo", swapColors: false, session: dana))
        let phone = try #require(dana.offlinePartner)
        let couple = try #require(dana.couple?.id)

        let sender = UsStore()
        #expect(await sender.send(to: try #require(dana.profile?.id), session: morgan), "\(sender.message ?? "")")
        let inbox = UsStore()
        await inbox.load(session: dana)
        let offer = try #require(inbox.state.value?.incoming.first)
        #expect(offer.offer?.id == phone.id && !offer.isClaim)

        #expect(await inbox.respond(offer, accept: true, session: dana), "\(inbox.message ?? "")")
        await morgan.refresh()
        #expect(dana.partner?.id == morgan.profile?.id && dana.offlinePartner == nil)
        #expect(dana.couple?.id == couple && morgan.couple?.id == couple)
        #expect(dana.profile?.color != morgan.profile?.color)
    }

    @Test func anOfferForARemovedPhonePartnerIsAnOrdinaryRequest() async throws {
        let dana = try await newPerson("Dana"), sam = try await newPerson("Sam")
        let us = UsStore()
        #expect(await us.addOnThisPhone(name: "Mo", swapColors: false, session: dana))
        #expect(await UsStore().send(to: try #require(dana.profile?.id), session: sam))
        #expect(await us.endCouple(session: dana))
        let request = try #require(us.state.value?.incoming.first)
        #expect(request.offer == nil && !request.isClaim)
        #expect(await us.respond(request, accept: true, session: dana), "\(us.message ?? "")")
        #expect(dana.partner?.id == sam.profile?.id)
    }

    @Test func aPhonePartnersReviewIsHiddenUntilMineIsSaved() {
        let me = UUID(), partner = UUID()
        let theirs = Review(id: UUID(), ideaId: UUID(), authorId: partner, enteredById: me, rating: 2, body: nil, createdAt: .now, updatedAt: .now)
        #expect(ReviewText.visible([theirs], me: me, phonePartner: partner).isEmpty)
        var own = theirs
        own.authorId = me
        #expect(ReviewText.visible([theirs, own], me: me, phonePartner: partner).count == 2)
    }

    @Test func unpairingHidesHistoryAndPairingAgainReopens() async throws {
        let ana = try await newPerson("Ana"), ben = try await newPerson("Ben")
        #expect(await UsStore().respond(try await request(from: ana, to: ben), accept: true, session: ben))
        await ana.refresh()
        let couple = try #require(ana.couple?.id)
        let idea = try await ana.apis.ideas.create(NewIdea(creatorId: try #require(ana.profile?.id), coupleId: couple, title: "Ferry"))
        try await ana.apis.ideas.complete(id: idea.id)

        let us = UsStore()
        #expect(await us.saveDates(datingSince: DateParsing.parse("2024-05-01"), engagedOn: nil, marriedOn: nil, session: ana))
        #expect(ana.couple.map { DayDate.string($0.datingSince ?? .now) } == "2024-05-01" && ana.couple?.relationshipStage == "dating")
        #expect(await us.saveDates(datingSince: nil, engagedOn: nil, marriedOn: nil, session: ana))
        #expect(ana.couple?.datingSince == nil && ana.couple?.relationshipStage == nil)

        #expect(await us.endCouple(session: ana))
        #expect(ana.couple == nil)
        let memories = MemoriesStore()
        await memories.refresh(session: ana, force: true)
        #expect(memories.state.value?.isEmpty == true)             // hidden outside Past relationships
        await us.load(session: ana)
        #expect(us.state.value?.hasPastRelationships == true)
        let past = PastRelationshipsStore()
        await past.load(session: ana)
        #expect(past.state.value?.map(\.id) == [couple])
        #expect(try await ana.apis.ideas.lived(couple: couple).map(\.id) == [idea.id])
        #expect(ana.person(try #require(ben.profile?.id))?.name == "Ben")
        await #expect(throws: AppError.notAllowed) { try await ana.apis.ideas.complete(id: idea.id) }

        #expect(await UsStore().respond(try await request(from: ben, to: ana), accept: true, session: ana))
        #expect(ana.couple?.id == couple)
        await past.load(session: ana)
        #expect(past.state.value?.isEmpty == true)
        await us.load(session: ana)
        #expect(us.state.value?.hasPastRelationships == false)
    }

    @Test func eitherPartnerCanCompleteAndBothAreAskedToReview() async throws {
        let ana = try await newPerson("Ana"), ben = try await newPerson("Ben")
        #expect(await UsStore().respond(try await request(from: ana, to: ben), accept: true, session: ben))
        await ana.refresh()
        let idea = try await ana.apis.ideas.create(NewIdea(creatorId: try #require(ana.profile?.id), coupleId: ana.couple?.id, title: "Tide pools"))
        try await ben.apis.ideas.complete(id: idea.id)          // the one who didn't plan it
        for session in [ana, ben] {
            let dot = ReviewDotStore()
            await dot.refresh(session.apis.reviews, me: try #require(session.profile?.id), changes: session.changes)
            #expect(dot.pendingCount == 1)
        }
        // A color swap by one partner reaches the other's screens after a refresh.
        let before = ben.changes.version(.plan)
        try await ana.apis.pairing.swapColors()
        await ben.refresh()
        #expect(ben.profile?.color != ben.partner?.color && ben.changes.version(.plan) > before)
    }

    @Test func jordansCardReadsTheSeededDatesAndStage() async throws {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        try await client.auth.signIn(email: "jordan@lovelog.test", password: SeedDB.password)
        let jordan = SessionStore(client: client)
        await jordan.restore()
        let couple = try #require(jordan.couple)
        #expect(couple.relationshipStage == "engaged")
        #expect(couple.datingSince.map(DayDate.string) == "2023-02-14")
    }
}
