import Foundation
import Testing
@testable import LoveLog

/// Decodes every table and RPC result the app reads from the seeded local database, so a schema change
/// that the Swift models don't follow fails here instead of on a user's phone.
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct ContractTests {

    // MARK: lookups

    @Test func lookupsDecode() async throws {
        let jordan = try await SeedDB.signIn("jordan")
        let palette = try await jordan.apis.profiles.palette()
        #expect(palette.map(\.key).contains("rose"))
        #expect(palette.first { $0.key == "rose" }?.hex == "#B15366")
        let categories = try await jordan.apis.profiles.categories()
        #expect(categories.count >= 4)
    }

    // MARK: a paired couple with history

    @Test func jordanSeesTheCouplesWorld() async throws {
        let jordan = try await SeedDB.signIn("jordan")
        let apis = jordan.apis

        let me = try #require(try await apis.profiles.myProfile(authUserId: jordan.userId))
        #expect(me.name == "Jordan")
        #expect(me.handle == "jordan")
        #expect(me.color == "rose")
        #expect(me.onboardingStep == .done)
        #expect(!me.isPhoneOnly)

        let couples = try await apis.pairing.myCouples()
        let couple = try #require(couples.first { $0.status == .accepted })
        #expect(couple.partnerId(of: me.id) == SeedDB.Person.sam)
        #expect(couple.datingSince != nil && couple.engagedOn != nil && couple.marriedOn == nil)

        let ideas = try await apis.ideas.list()
        let ids = Set(ideas.map(\.id))
        #expect(ids.isSuperset(of: [SeedDB.Idea.pastaDinner, SeedDB.Idea.kayak, SeedDB.Idea.sunsetHike, SeedDB.Idea.pottery, SeedDB.Idea.surprise]))
        #expect(ids.contains(SeedDB.Idea.caseyCrawl))                // published by a stranger
        #expect(!ids.contains(SeedDB.Idea.rileyMarket))              // someone else's solo idea
        let pasta = try #require(ideas.first { $0.id == SeedDB.Idea.pastaDinner })
        #expect(pasta.status == .idea && pasta.scheduledAt != nil && pasta.category == "dinner")
        #expect(pasta.coupleId == couple.id)
        let location = try #require(pasta.location)
        #expect(abs(location.latitude - 45.5231) < 1e-6 && abs(location.longitude - -122.6765) < 1e-6)
        let surprise = try #require(ideas.first { $0.id == SeedDB.Idea.surprise })
        #expect(surprise.visibility == .private)
        let hike = try #require(ideas.first { $0.id == SeedDB.Idea.sunsetHike })
        #expect(hike.isPublished && hike.status == .completed && hike.completedBy == SeedDB.Person.jordan)

        // both reviews are readable because Jordan has saved theirs
        let reviews = try await apis.reviews.reviews(ideaIds: [SeedDB.Idea.sunsetHike])
        #expect(Set(reviews.map(\.authorId)) == [SeedDB.Person.jordan, SeedDB.Person.sam])
        #expect(reviews.first { $0.authorId == SeedDB.Person.jordan }?.rating == 5)
        let photos = try await apis.reviews.photos(reviewIds: reviews.map(\.id))
        #expect(photos.count == 2)
        #expect(photos.first { $0.shareable } != nil)

        #expect(try await apis.reviews.pending().isEmpty)             // Jordan has reviewed everything
        let stats = try #require(try await apis.community.stats(ideaId: SeedDB.Idea.sunsetHike))
        #expect(stats.ratingCount == 2 && stats.avgRating == 4.5)
        #expect(try await apis.community.blocks().isEmpty)
    }

    @Test func samOwesAReviewAndCannotYetSeeJordansPotteryReview() async throws {
        let sam = try await SeedDB.signIn("sam")
        let pending = try await sam.apis.reviews.pending()
        #expect(pending.map(\.ideaId) == [SeedDB.Idea.pottery])
        #expect(pending.first?.reviewerId == SeedDB.Person.sam)
        #expect(pending.first?.completedAt != nil)
        let reviews = try await sam.apis.reviews.reviews(ideaIds: [SeedDB.Idea.pottery])
        #expect(reviews.isEmpty)                                      // hidden until Sam saves theirs
        let ideas = try await sam.apis.ideas.list()
        #expect(!ideas.contains { $0.id == SeedDB.Idea.surprise })    // private until completed
    }

    // MARK: solo, phone-only, stranger

    @Test func rileyIsSolo() async throws {
        let riley = try await SeedDB.signIn("riley")
        // earlier round-trip runs leave cancelled invites behind; only live ones count
        #expect(try await riley.apis.pairing.myCouples().filter { [.pending, .accepted].contains($0.status) }.isEmpty)
        let ideas = try await riley.apis.ideas.list()
        let solo = ideas.filter { $0.creatorId == SeedDB.Person.riley }
        #expect(solo.count == 2 && solo.allSatisfy { $0.coupleId == nil })
        #expect(try await riley.apis.reviews.pending().isEmpty)
    }

    @Test func danaHasAPartnerOnThisPhone() async throws {
        let dana = try await SeedDB.signIn("dana")
        let profiles = try await dana.apis.profiles.profiles(ids: [SeedDB.Person.dana, SeedDB.Person.morgan])
        let morgan = try #require(profiles.first { $0.id == SeedDB.Person.morgan })
        #expect(morgan.isPhoneOnly && morgan.managedBy == SeedDB.Person.dana && morgan.handle == nil && morgan.authUserId == nil)
        let pending = try await dana.apis.reviews.pending()
        #expect(pending.map(\.reviewerId) == [SeedDB.Person.morgan])   // Morgan's review is still owed
        let reviews = try await dana.apis.reviews.reviews(ideaIds: [SeedDB.Idea.danaGames])
        #expect(reviews.count == 1 && !reviews[0].wasWrittenOnAnotherPhone)
    }

    @Test func caseyIsAStrangerWhoPublished() async throws {
        let casey = try await SeedDB.signIn("casey")
        // earlier round-trip runs leave cancelled invites behind; only live ones count
        #expect(try await casey.apis.pairing.myCouples().filter { [.pending, .accepted].contains($0.status) }.isEmpty)
        let feed = try await casey.apis.community.discover()
        // other people's dates only; other suites publish and remove their own, so look for the seeded ones
        #expect(feed.contains { $0.ideaId == SeedDB.Idea.sunsetHike })
        #expect(!feed.contains { $0.ideaId == SeedDB.Idea.caseyCrawl })
        let stats = try #require(try await casey.apis.community.stats(ideaId: SeedDB.Idea.sunsetHike))
        #expect(stats.viewCount == 0 && stats.addedCount == 0)
        #expect(try await casey.apis.community.stats(ideaId: SeedDB.Idea.pottery) == nil)   // not visible to strangers
    }

    // MARK: RPC results

    @Test func discoverSortsNearestAndHonorsRadius() async throws {
        let riley = try await SeedDB.signIn("riley")
        let powell = GeoPoint(latitude: 45.4891, longitude: -122.4947)
        let seeded: Set<UUID> = [SeedDB.Idea.sunsetHike, SeedDB.Idea.caseyCrawl]
        let nearest = try await riley.apis.community.discover(near: powell, limit: 100).filter { seeded.contains($0.ideaId) }
        #expect(nearest.map(\.ideaId) == [SeedDB.Idea.sunsetHike, SeedDB.Idea.caseyCrawl])
        #expect((nearest.first?.distanceM ?? 1) < 1)
        #expect((nearest.last?.distanceM ?? 0) > 5_000)
        let nearby = try await riley.apis.community.discover(near: powell, radiusMeters: 5_000)
        #expect(nearby.map(\.ideaId) == [SeedDB.Idea.sunsetHike])
        #expect(nearby.first?.avgRating == 4.5)
        #expect(nearby.first?.location != nil)
        #expect(try await riley.apis.community.discover(limit: 1, offset: 500).isEmpty)
    }

    @Test func searchAndHandleChecks() async throws {
        let jordan = try await SeedDB.signIn("jordan")
        let hits = try await jordan.apis.pairing.searchProfiles("sa")
        #expect(hits.map(\.handle) == ["sam"])
        #expect(hits.first?.color == "teal")
        #expect(try await jordan.apis.pairing.searchProfiles("j").isEmpty)
        #expect(try await jordan.apis.profiles.handleAvailable("sam") == false)
        #expect(try await jordan.apis.profiles.handleAvailable("jordan") == true)
        #expect(try await jordan.apis.profiles.handleAvailable("brand.new") == true)
    }

    // MARK: write paths (each cleans up after itself)

    @Test func ideaLifecycleRoundTrip() async throws {
        let riley = try await SeedDB.signIn("riley")
        let apis = riley.apis
        let place = GeoPoint(latitude: 45.52, longitude: -122.68)
        let created = try await apis.ideas.create(NewIdea(creatorId: riley.userId, title: "Contract test date", category: "playful",
                                                          placeName: "Test Place", location: place, scheduledAt: Date().addingTimeInterval(3600)))
        #expect(created.status == .idea && created.coupleId == nil && created.visibility == .shared)
        #expect(created.location == place)

        let renamed = try await apis.ideas.update(id: created.id, IdeaUpdate(title: "Renamed"))
        #expect(renamed.title == "Renamed" && renamed.placeName == "Test Place")

        try await apis.ideas.complete(id: created.id, at: Date().addingTimeInterval(-86_400))
        let done = try await apis.ideas.idea(id: created.id)
        #expect(done.status == .completed && done.completedBy == riley.userId && done.completedAt != nil)

        let review = try await apis.reviews.create(NewReview(ideaId: created.id, authorId: riley.userId, enteredById: riley.userId, rating: 4, body: "Nice."))
        #expect(review.rating == 4 && review.body == "Nice.")
        let edited = try await apis.reviews.update(id: review.id, rating: 5, body: nil)
        #expect(edited.rating == 5)
        #expect(try await apis.reviews.pending().contains { $0.ideaId == created.id } == false)

        try await apis.ideas.delete(id: created.id)                  // reviews go with it
        #expect(try await apis.reviews.reviews(ideaIds: [created.id]).isEmpty)
    }

    @Test func requestRoundTripAndErrors() async throws {
        let casey = try await SeedDB.signIn("casey")
        let requestId = try await casey.apis.pairing.sendRequest(to: SeedDB.Person.riley)
        let mine = try await casey.apis.pairing.myCouples()
        let sent = try #require(mine.first { $0.id == requestId })
        #expect(sent.status == .pending && sent.inviterId == SeedDB.Person.casey)
        try await casey.apis.pairing.cancelRequest(requestId)

        // rules come back as typed errors, not strings to parse in a view
        await #expect(throws: AppError.notAllowed) { try await casey.apis.ideas.complete(id: SeedDB.Idea.pottery) }
        await #expect(throws: AppError.conflict(message: "cannot pair with yourself")) {
            try await casey.apis.pairing.sendRequest(to: SeedDB.Person.casey)
        }
        await #expect(throws: AppError.self) { try await SeedDB.signedOut().apis.profiles.handleAvailable("x1") }
    }
}
