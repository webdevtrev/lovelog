import Foundation
import Testing
@testable import LoveLog

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct EditProfileStoreTests {
    /// A fresh, fully onboarded person (so seeded people are never modified).
    private func person() async throws -> (SessionStore, Profile) {
        let tag = UUID().uuidString.prefix(8).lowercased()
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        _ = try await client.auth.signUp(email: "ep-\(tag)@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        let userId = try #require(client.auth.currentUser?.id)
        let profile = try await session.apis.profiles.createProfile(authUserId: userId, name: "Edie", handle: "ep\(tag)", onboardingStep: .done)
        session.adopt(profile)
        return (session, profile)
    }

    private func wait(_ store: EditProfileStore, _ status: HandleStatus) async {
        for _ in 0..<50 where store.handleStatus != status { try? await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func nothingToSaveUntilSomethingChanges() async throws {
        let (session, profile) = try await person()
        let store = EditProfileStore(session: session, profile: profile)
        #expect(!store.canSave)
        store.name = "Edith"
        #expect(store.canSave)
        store.name = "Edie"
        #expect(!store.canSave)
    }

    @Test func renamingAndNewHandleAreSaved() async throws {
        let (session, profile) = try await person()
        let store = EditProfileStore(session: session, profile: profile)
        store.name = "Edith"
        store.handle = "edith\(profile.id.uuidString.prefix(6).lowercased())"
        await wait(store, .available)
        #expect(await store.save())
        #expect(session.profile?.name == "Edith")
        #expect(session.profile?.handle == store.handle)
        let stored = try await session.apis.profiles.myProfile(authUserId: try #require(profile.authUserId))
        #expect(stored?.name == "Edith")
    }

    @Test func yourOwnHandleCountsAsAvailableAndATakenOneBlocksSave() async throws {
        let (session, profile) = try await person()
        let store = EditProfileStore(session: session, profile: profile)
        store.handle = "jordan"
        await wait(store, .taken)
        #expect(store.handleStatus == .taken)
        store.name = "Edith"
        #expect(!store.canSave)
        store.handle = profile.handle!
        #expect(store.handleStatus == .available)
        #expect(store.canSave)
    }

    @Test func pickingYourPartnersColorSwapsBothAndSaysSo() async throws {
        let (session, profile) = try await person()        // rose by default
        try await session.apis.pairing.addOfflinePartner(name: "Morgan")   // gets teal
        let store = EditProfileStore(session: session, profile: profile)
        await store.load()
        #expect(store.partner?.name == "Morgan")
        #expect(store.swapNote == nil)
        store.colorKey = "teal"
        #expect(store.swapNote == "Picking this swaps colors with Morgan for both of you.")
        #expect(await store.save())
        #expect(session.personColor == .teal)
        let partner = try await session.apis.profiles.profiles(ids: [try #require(store.partner?.id)]).first
        #expect(partner?.color == "rose")
    }
}
