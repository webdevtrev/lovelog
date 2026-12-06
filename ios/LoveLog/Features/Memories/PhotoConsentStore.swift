import Foundation
import Observation

/// Whether my partner may publish each of my photos (`review_photos.shareable`). Off until I turn it on, and I can
/// turn it off again: that also takes the photo out of a date they already published.
@Observable @MainActor
final class PhotoConsentStore {
    private(set) var allowed: Set<UUID>
    private(set) var isWorking = false
    private(set) var message: String?
    private let editable: Set<UUID>

    init(photos: [MemoryPhoto], editable: Set<UUID>) {
        allowed = Set(photos.filter(\.shareable).map(\.id))
        self.editable = editable
    }

    /// Mine, in a couple that has a real partner. A past couple can only take permission back.
    static func editableIDs(_ memory: Memory, me: UUID?, currentCouple: UUID?, partner: Profile?) -> Set<UUID> {
        guard let couple = memory.idea.coupleId else { return [] }
        let live = couple == currentCouple && partner.map { !$0.isPhoneOnly } == true
        return Set(memory.photos.filter { $0.authorId == me && (live || $0.shareable) }.map(\.id))
    }

    func canEdit(_ photo: MemoryPhoto) -> Bool { editable.contains(photo.id) }

    func set(_ photo: MemoryPhoto, to value: Bool, session: SessionStore) async {
        guard canEdit(photo), !isWorking, allowed.contains(photo.id) != value else { return }
        isWorking = true
        message = nil
        defer { isWorking = false }
        do {
            try await session.apis.reviews.setShareable(photoId: photo.id, value)
            if value { allowed.insert(photo.id) } else { allowed.remove(photo.id) }
            session.changes.invalidate(.memories, .community)
        } catch {
            message = "Couldn't change that. Please try again."
        }
    }
}
