import Foundation
import Supabase
import Testing
@testable import LoveLog

struct DiagnosticsTests {
    @Test func theLogKeepsTheNewestEntries() throws {
        let url = URL.temporaryDirectory.appending(path: "diag-\(UUID().uuidString).log")
        defer { try? FileManager.default.removeItem(at: url) }
        Diagnostics.append("old-old-old\n", to: url, limit: 20)
        Diagnostics.append("newest entry\n", to: url, limit: 20)
        let kept = try String(decoding: Data(contentsOf: url), as: UTF8.self)
        #expect(kept.hasSuffix("newest entry\n") && kept.utf8.count == 20)
    }
}

/// The offline pass: every change either happens or says why, and can be tried again.
@MainActor
@Suite(.serialized)
struct OfflineMutationTests {
    private func offline() -> SessionStore {
        let dead = Backend.makeClient(url: URL(string: "http://127.0.0.1:9")!, authStorage: MemoryAuthStorage())
        let session = SessionStore(client: dead)
        session.adopt(Profile(id: UUID(), authUserId: UUID(), managedBy: nil, name: "Off", handle: "off", color: "rose",
                              onboardingStep: .done, archived: false, deletedAt: nil, suspendedAt: nil, createdAt: .now, updatedAt: .now))
        return session
    }

    private let idea = Idea(id: UUID(), creatorId: UUID(), coupleId: nil, title: "Nowhere", description: nil, category: nil,
                            placeName: nil, address: nil, location: nil, status: .idea, scheduledAt: nil, completedAt: nil,
                            completedBy: nil, visibility: .shared, sharedAt: nil, sharedBy: nil, originIdeaId: nil,
                            hiddenAt: nil, hiddenReason: nil, createdAt: .now, updatedAt: .now)

    @Test func ideasAndReviewsKeepWhatWasTypedAndSayTheyFailed() async {
        let session = offline()
        let editor = IdeaEditorStore()
        editor.title = "Keep me"
        #expect(await editor.save(session: session) == nil)
        #expect(editor.error != nil && editor.title == "Keep me" && editor.canSave)

        let detail = IdeaDetailStore(idea: idea)
        await detail.complete(at: nil, session: session)
        #expect(detail.error != nil && detail.idea.status == .idea && !detail.isWorking)
        await detail.delete(session: session)
        #expect(!detail.isDeleted && detail.error != nil)

        let composer = ReviewComposerStore(idea: idea)
        composer.rating = 4
        composer.text = "Still here"
        await composer.save(session: session)
        #expect(composer.saved == nil && composer.error != nil && composer.text == "Still here" && composer.canSave)
        #expect(session.changes.version(.plan) == 0 && session.changes.version(.reviews) == 0)
    }

    @Test func pairingAndCommunityActionsExplainAndCanBeRetried() async {
        let session = offline()
        let us = UsStore()
        #expect(await us.send(to: UUID(), session: session) == false)
        #expect(us.message != nil && !us.isWorking)

        let publishing = PublishStore()
        #expect(await publishing.publish(idea, photos: [], session: session) == false)
        #expect(publishing.message != nil && !publishing.isWorking)
        #expect(session.changes.version(.community) == 0)

        let feed = DiscoverStore()
        await feed.add(idea.id, session: session)
        #expect(feed.added.isEmpty && feed.message != nil && !feed.isWorking)
        await feed.refresh(session: session)
        #expect(feed.state.value == nil)
        if case .failed = feed.state {} else { Issue.record("expected an error state with a retry") }
    }
}

@MainActor
struct ArchiveNoteTests {
    @Test func aDeletedPartnerIsNotSaidToSeeOrReopenAnything() {
        var partner = Profile(id: UUID(), authUserId: UUID(), managedBy: nil, name: "Sam", handle: "sam", color: "teal",
                              onboardingStep: .done, archived: false, deletedAt: nil, suspendedAt: nil, createdAt: .now, updatedAt: .now)
        #expect(PastRelationshipsStore.note(partner).contains("Pair again"))
        partner.authUserId = nil
        partner.deletedAt = .now
        let note = PastRelationshipsStore.note(partner)
        #expect(note.contains("deleted") && !note.contains("Pair again") && !note.contains("sees"))
    }
}
