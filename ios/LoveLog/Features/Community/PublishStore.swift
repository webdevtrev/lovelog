import Foundation
import Observation

/// One memory's community side: publishing with picked photos, its numbers, and taking it back.
@Observable @MainActor
final class PublishStore {
    private(set) var stats: CommunityStats?
    private(set) var statsFailed = false
    private(set) var isWorking = false
    private(set) var message: String?
    var picked: Set<UUID> = []

    func clearMessage() { message = nil }

    /// Mine are ticked to start. A partner's photos are always an opt-in.
    func preselect(_ photos: [MemoryPhoto], me: UUID?) { picked = Set(photos.filter { $0.authorId == me }.map(\.id)) }

    /// Editing a published date: tick what is published now, so saving changes only what the person changes.
    func preselectPublished(_ idea: Idea, photos: [MemoryPhoto], session: SessionStore) async {
        guard let rows = try? await session.apis.community.sharedPhotos(ideaIds: [idea.id]) else { return }
        let published = Set(rows.compactMap { $0.reviewPhotos?.id })
        picked = Self.published(published, among: photos, me: session.profile?.id, phonePartner: session.offlinePartner?.id)
    }

    /// The published photos that can still be kept: one that is no longer cleared drops out.
    static func published(_ ids: Set<UUID>, among photos: [MemoryPhoto], me: UUID?, phonePartner: UUID?) -> Set<UUID> {
        Set(photos.filter { ids.contains($0.id) && canPick($0, me: me, phonePartner: phonePartner) }.map(\.id))
    }

    /// A real partner's photo needs their permission; mine and the partner-on-this-phone's don't.
    static func canPick(_ photo: MemoryPhoto, me: UUID?, phonePartner: UUID?) -> Bool {
        photo.authorId == me || photo.authorId == phonePartner || photo.shareable
    }

    func loadStats(_ idea: Idea, session: SessionStore) async {
        guard idea.isPublished else { stats = nil; return }
        statsFailed = false
        do { stats = try await session.apis.community.stats(ideaId: idea.id) } catch { statsFailed = true }
    }

    func publish(_ idea: Idea, photos: [MemoryPhoto], session: SessionStore) async -> Bool {
        let ordered = photos.map(\.id).filter(picked.contains)
        return await act(session) { try await session.apis.community.publish(ideaId: idea.id, photoIds: ordered) }
    }

    func unpublish(_ idea: Idea, session: SessionStore) async -> Bool {
        await act(session) { try await session.apis.community.unpublish(ideaId: idea.id) }
    }

    private func act(_ session: SessionStore, _ operation: () async throws -> Void) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            try await operation()
            session.changes.invalidate(.community, .memories)
            return true
        } catch {
            message = CommunityText.message(AppError(error))
            return false
        }
    }
}
