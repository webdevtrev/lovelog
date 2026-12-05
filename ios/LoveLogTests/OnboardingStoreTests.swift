import Foundation
import Supabase
import Testing
@testable import LoveLog

@MainActor
struct OnboardingRulesTests {
    @Test func theGivenNameIsWhatGetsPrefilled() {
        #expect(AppleName(given: "Mary Jane", full: "Mary Jane Watson").firstName == "Mary Jane")
    }

    @Test func anAccountWithOnlyAFullNamePrefillsItsFirstWord() {
        #expect(AppleName(given: nil, full: "Riley Jones").firstName == "Riley")
        #expect(AppleName(given: "  ", full: " Riley  Jones ").firstName == "Riley")
    }

    @Test func noNameFromAppleLeavesTheFieldEmpty() {
        #expect(AppleName(given: nil, full: nil).firstName == "")
        #expect(AppleName(given: "", full: "  ").firstName == "")
    }

    @Test func handlesAreLowercasedAndStripOfAt() {
        #expect(OnboardingStore.normalized(handle: " @Riley.J ") == "riley.j")
    }

    @Test func handleValidationMatchesTheDatabaseRule() {
        #expect(OnboardingStore.isValid(handle: "ab"))
        #expect(OnboardingStore.isValid(handle: "a.b_9"))
        #expect(!OnboardingStore.isValid(handle: "a"))
        #expect(!OnboardingStore.isValid(handle: "Riley"))
        #expect(!OnboardingStore.isValid(handle: "has space"))
        #expect(!OnboardingStore.isValid(handle: String(repeating: "a", count: 31)))
    }
}

@MainActor
@Suite(.serialized, .enabled(if: SeedDB.isReachable, "needs `supabase start` with supabase/seed.sql loaded"))
struct OnboardingStoreTests {
    private func freshSession() async throws -> (SessionStore, String) {
        let tag = UUID().uuidString.prefix(8).lowercased()
        let client = Backend.makeClient(authStorage: MemoryAuthStorage())
        _ = try await client.auth.signUp(email: "ob-\(tag)@lovelog.test", password: SeedDB.password)
        let session = SessionStore(client: client)
        await session.restore()
        return (session, "ob\(tag)")
    }

    private func waitForHandle(_ store: OnboardingStore, _ status: HandleStatus) async {
        for _ in 0..<50 where store.handleStatus != status { try? await Task.sleep(for: .milliseconds(100)) }
    }

    @Test func fullFlowSavesEachStepAndEndsOnTheTabs() async throws {
        let (session, handle) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        #expect(store.step == .name)

        store.name = "Quinn"
        store.handle = handle
        store.handleChanged()
        await waitForHandle(store, .available)
        #expect(store.canContinueFromName)
        await store.continueFromName()
        #expect(store.step == .color)
        guard case .onboarding(let afterName?) = session.phase else { Issue.record("expected onboarding, got \(session.phase)"); return }
        #expect(afterName.handle == handle && afterName.onboardingStep == .color)

        store.colorKey = "teal"
        await store.continueFromColor()
        #expect(store.step == .pair)
        #expect(session.profile?.color == "teal")
        #expect(session.personColor == .teal)

        store.partnerName = "Morgan"
        await store.addOnThisPhone()
        #expect(store.outcome == .onThisPhone(name: "Morgan"))
        #expect(session.phase != .ready(session.profile!))   // not done until "Start planning"

        await store.finish()
        guard case .ready(let done) = session.phase else { Issue.record("expected ready, got \(session.phase)"); return }
        #expect(done.name == "Quinn")
        let couples = try await session.apis.pairing.myCouples()
        #expect(couples.count == 1 && couples[0].status == .accepted)
        let partner = try await session.apis.profiles.profiles(ids: [couples[0].invitedId])
        #expect(partner.first?.color == "rose")             // the color Quinn didn't pick
        #expect(session.couple?.id == couples[0].id)        // and the tabs open already knowing about them
    }

    @Test func prefillTakesOnlyTheFirstNameFromTheAccount() async throws {
        for (metadata, expected) in [(["full_name": "Mary Jane Watson", "given_name": "Mary Jane"], "Mary Jane"),
                                     (["full_name": "Riley Jones"], "Riley"), ([:], "")] {
            let (session, _) = try await freshSession()
            if !metadata.isEmpty {
                try await session.client.auth.update(user: UserAttributes(data: metadata.mapValues { .string($0) }))
            }
            let store = OnboardingStore(session: session, profile: nil)
            await store.prefill()
            #expect(store.name == expected)
        }
    }

    @Test func theSuggestedHandleFollowsTheNameUntilThePersonEditsIt() async throws {
        let (session, _) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        for typed in ["Q", "Qu", "Quinn"] {
            store.name = typed
            store.nameChanged()
            store.handleChanged()        // the view's onChange echoing the suggestion back
        }
        #expect(store.handle == "quinn")
        store.handle = "mine"
        store.handleChanged()
        store.name = "Quinn Lee"
        store.nameChanged()
        #expect(store.handle == "mine")
    }

    @Test func aTakenHandleIsReportedAndBlocksContinue() async throws {
        let (session, _) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        store.name = "Impostor"
        store.handle = "jordan"
        store.handleChanged()
        await waitForHandle(store, .taken)
        #expect(store.handleStatus == .taken)
        #expect(!store.canContinueFromName)
    }

    @Test func invalidHandlesNeverReachTheServer() async throws {
        let (session, _) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        store.handle = "Not Valid!"
        store.handleChanged()
        #expect(store.handleStatus == .invalid)
        store.name = "X"
        await store.continueFromName()
        #expect(session.profile == nil)
    }

    @Test func skippingPairingStillFinishesOnboarding() async throws {
        let (session, handle) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        store.name = "Sky"; store.handle = handle; store.handleChanged()
        await waitForHandle(store, .available)
        await store.continueFromName()
        await store.continueFromColor()
        store.skipPairing()
        #expect(store.outcome == .skipped)
        await store.finish()
        guard case .ready = session.phase else { Issue.record("expected ready, got \(session.phase)"); return }
        #expect(try await session.apis.pairing.myCouples().isEmpty)
    }

    @Test func resumesAtTheSavedStep() async throws {
        let (session, handle) = try await freshSession()
        let first = OnboardingStore(session: session, profile: nil)
        first.name = "Rae"; first.handle = handle; first.handleChanged()
        await waitForHandle(first, .available)
        await first.continueFromName()

        let again = OnboardingStore(session: session, profile: session.profile)
        #expect(again.step == .color)
        #expect(again.name == "Rae" && again.handle == handle)
    }

    @Test func searchFindsPeopleByHandleAndSendsARequest() async throws {
        let (session, handle) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        store.name = "Wren"; store.handle = handle; store.handleChanged()
        await waitForHandle(store, .available)
        await store.continueFromName()
        await store.continueFromColor()

        let casey = try #require(try await session.apis.pairing.searchProfiles("casey").first)
        await store.sendRequest(to: casey)
        #expect(store.outcome == .requested(name: "Casey"))
        let couples = try await session.apis.pairing.myCouples()
        #expect(couples.first?.status == .pending)
        try await session.apis.pairing.cancelRequest(couples[0].id)   // leave casey's inbox clean for other suites
    }

    private func onboardingAtPairStep(_ name: String) async throws -> (SessionStore, OnboardingStore, String) {
        let (session, handle) = try await freshSession()
        let store = OnboardingStore(session: session, profile: nil)
        store.name = name; store.handle = handle; store.handleChanged()
        await waitForHandle(store, .available)
        await store.continueFromName()
        await store.continueFromColor()
        return (session, store, handle)
    }

    @Test func aRefusedRequestSaysWhyNextToThatPerson() async throws {
        let (session, store, _) = try await onboardingAtPairStep("Wren")
        let jordan = try #require(try await session.apis.pairing.searchProfiles("jordan").first)
        await store.sendRequest(to: jordan)
        #expect(store.outcome == nil)
        #expect(store.pairing.sendFailure == SendFailure(recipient: jordan.id, message: "@jordan is already paired."))
    }

    @Test func aRequestWaitingDuringOnboardingCanBeAcceptedAndReachesTheTabsPaired() async throws {
        let (session, store, handle) = try await onboardingAtPairStep("Newcomer")
        let (host, hostStore, _) = try await onboardingAtPairStep("Host")
        hostStore.skipPairing()
        await hostStore.finish()
        let us = UsStore()
        #expect(await us.addOnThisPhone(name: "Morgan", swapColors: false, session: host))
        let mine = try #require(try await host.apis.pairing.searchProfiles(handle).first)
        #expect(await us.send(to: mine.id, claiming: host.offlinePartner?.id, session: host), "\(us.message ?? "")")

        await store.loadRequests()
        let request = try #require(store.incoming.first)
        #expect(request.isClaim && request.offer == nil)
        #expect(await store.pairing.respond(request, accept: true, session: session))
        store.didPair(with: request.other.name)
        await store.finish()
        guard case .ready = session.phase else { Issue.record("expected ready, got \(session.phase)"); return }
        #expect(session.partner?.name == "Host")
    }
}
