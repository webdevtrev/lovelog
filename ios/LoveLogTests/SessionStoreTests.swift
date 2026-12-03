import Foundation
import Supabase
import Testing
@testable import LoveLog

struct SessionRoutingTests {
    private func profile(step: OnboardingStep, color: String = "teal") -> Profile {
        Profile(id: UUID(), authUserId: UUID(), managedBy: nil, name: "Sam", handle: "sam", color: color,
                onboardingStep: step, archived: false, deletedAt: nil, suspendedAt: nil, createdAt: .now, updatedAt: .now)
    }

    @Test func noSessionGoesToWelcomeWhatEverTheProfile() {
        #expect(SessionPhase.route(hasSession: false, profile: nil) == .signedOut)
        #expect(SessionPhase.route(hasSession: false, profile: profile(step: .done)) == .signedOut)
    }

    @Test func missingProfileOrUnfinishedStepGoesToOnboarding() {
        #expect(SessionPhase.route(hasSession: true, profile: nil) == .onboarding(nil))
        for step in [OnboardingStep.name, .color, .pair] {
            let p = profile(step: step)
            #expect(SessionPhase.route(hasSession: true, profile: p) == .onboarding(p), "step \(step)")
        }
    }

    @Test func finishedProfileGoesToTabs() {
        let p = profile(step: .done)
        #expect(SessionPhase.route(hasSession: true, profile: p) == .ready(p))
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct SessionStoreTests {
    private func store(signedInAs handle: String?) async throws -> SessionStore {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        if let handle { try await client.auth.signIn(email: "\(handle)@lovelog.test", password: SeedDB.password) }
        return SessionStore(client: client)
    }

    @Test func noSavedSessionIsSignedOut() async throws {
        let session = try await store(signedInAs: nil)
        await session.restore()
        #expect(session.phase == .signedOut)
        #expect(session.profile == nil)
    }

    @Test func finishedProfilesReachTheTabsInTheirOwnColor() async throws {
        let jordan = try await store(signedInAs: "jordan")
        await jordan.restore()
        guard case .ready(let profile) = jordan.phase else { Issue.record("expected ready, got \(jordan.phase)"); return }
        #expect(profile.name == "Jordan")
        #expect(jordan.personColor == .rose)
        #expect(!jordan.palette.isEmpty)

        let sam = try await store(signedInAs: "sam")
        await sam.restore()
        #expect(sam.personColor == .teal)
    }

    @Test func aNewUserWithoutAProfileGoesToOnboarding() async throws {
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        _ = try await client.auth.signUp(email: "new-\(UUID().uuidString.prefix(8).lowercased())@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        #expect(session.phase == .onboarding(nil))
        #expect(session.personColor == .rose)          // before a color is chosen
    }

    @Test func signOutReturnsToWelcomeAndEndsTheSession() async throws {
        let session = try await store(signedInAs: "riley")
        await session.restore()
        guard case .ready = session.phase else { Issue.record("expected ready"); return }
        await session.signOut()
        #expect(session.phase == .signedOut)
        #expect(session.palette.isEmpty)
        await session.restore()                         // nothing left to restore
        #expect(session.phase == .signedOut)
    }

    @Test func anUnreachableHostWithNoSavedSessionIsSignedOut() async throws {
        let dead = Backend.makeClient(url: URL(string: "http://127.0.0.1:9")!, authStorage: MemoryAuthStorage())
        let session = SessionStore(client: dead)
        await session.restore()
        #expect(session.phase == .signedOut)
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable && SeedDB.functionsServed, "needs `supabase start` and `supabase functions serve`"))
struct DeleteAccountTests {
    private func onboardedPerson() async throws -> (SessionStore, String) {
        let tag = UUID().uuidString.prefix(8).lowercased()
        let email = "del-\(tag)@lovelog.test"
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        _ = try await client.auth.signUp(email: email, password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        let profile = try await session.apis.profiles.createProfile(
            authUserId: try #require(client.auth.currentUser?.id), name: "Gone", handle: "del\(tag)", onboardingStep: .done)
        session.adopt(profile)
        return (session, email)
    }

    @Test func deletingTheAccountEndsTheSessionAndTheLoginStopsWorking() async throws {
        let (session, email) = try await onboardedPerson()
        #expect(await session.deleteAccount() == nil)
        #expect(session.phase == .signedOut)
        #expect(session.palette.isEmpty)

        let other = Backend.makeClient(authStorage: MemoryAuthStorage())
        await #expect(throws: (any Error).self) { try await other.auth.signIn(email: email, password: SeedDB.password) }
    }

    @Test func aFailedDeleteLeavesThePersonSignedIn() async throws {
        let (session, _) = try await onboardedPerson()
        try await session.client.auth.signOut(scope: .local)      // no valid session: the function must refuse
        let error = await session.deleteAccount()
        #expect(error != nil)
        #expect(session.phase != .signedOut)
    }
}
