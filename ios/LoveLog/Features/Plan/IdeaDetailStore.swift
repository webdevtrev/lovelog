import Foundation
import Observation

@Observable @MainActor
final class IdeaDetailStore {
    private(set) var idea: Idea
    /// Only what I'm allowed to read: a partner's review appears after I've saved mine.
    private(set) var reviews: Loadable<[Review]> = .idle
    private(set) var isWorking = false
    /// Everyone who has reviewed, readable or not. nil when that couldn't be asked.
    private(set) var reviewedBy: Set<UUID>?
    private(set) var error: AppError?
    private(set) var isDeleted = false

    init(idea: Idea) { self.idea = idea }

    /// Archived couples (and anything not mine) are read-only. The database enforces it; this only hides controls.
    func canEdit(me: UUID?, couple: UUID?) -> Bool {
        if let owner = idea.coupleId { return owner == couple }
        return idea.creatorId == me
    }

    /// A published memory has to be unpublished before it can be deleted.
    func canDelete(me: UUID?, couple: UUID?) -> Bool { canEdit(me: me, couple: couple) && !idea.isPublished }

    func adopt(_ updated: Idea) { idea = updated }

    func load(session: SessionStore) async {
        error = nil
        do {
            idea = try await session.apis.ideas.idea(id: idea.id)
            if idea.status == .completed {
                if reviews.value == nil { reviews = .loading }
                let readable = try await session.apis.reviews.reviews(ideaIds: [idea.id])
                reviews = .loaded(ReviewText.visible(readable, me: session.profile?.id, phonePartner: session.offlinePartner?.id))
                reviewedBy = (try? await session.apis.reviews.reviewedBy(ideaIds: [idea.id])).map { Set($0.map(\.authorId)) }
            }
        } catch {
            if idea.status == .completed, reviews.value == nil { reviews = .failed(AppError(error)) }
        }
    }

    /// "We did this". nil means now.
    func complete(at date: Date?, session: SessionStore) async {
        await work {
            try await session.apis.ideas.complete(id: idea.id, at: date)
            session.changes.invalidate(.plan, .reviews, .memories)
            await load(session: session)
        }
    }

    /// Lets my partner see a surprise before we've lived it.
    func reveal(session: SessionStore) async {
        await work {
            try await session.apis.ideas.reveal(id: idea.id)
            session.changes.invalidate(.plan)
            await load(session: session)
        }
    }

    func delete(session: SessionStore) async {
        await work {
            try await session.apis.ideas.delete(id: idea.id)
            session.changes.invalidate(.plan, .reviews, .memories)
            isDeleted = true
        }
    }

    private func work(_ operation: () async throws -> Void) async {
        guard !isWorking else { return }
        isWorking = true
        error = nil
        defer { isWorking = false }
        do { try await operation() } catch { self.error = AppError(error) }
    }
}
