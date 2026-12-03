import Foundation
import Observation

/// A review being written. The review is saved first, then each photo on its own, so a failed upload never
/// loses the words: the review stands, and the photo can be retried.
@Observable @MainActor
final class ReviewComposerStore {
    static let photoLimit = 6

    struct Draft: Identifiable, Equatable {
        enum Status: Equatable { case waiting, uploading, done, failed }
        let id = UUID()
        let photo: ProcessedPhoto
        var status = Status.waiting
        /// Set once the file is in storage, so a retry only has to add the row.
        var uploadedPath: String?
    }

    let idea: Idea
    var rating: Int?
    var text = ""
    private(set) var drafts: [Draft] = []
    private(set) var saved: Review?
    private(set) var isSaving = false
    private(set) var error: AppError?
    private(set) var unreadablePhotos = 0

    init(idea: Idea) { self.idea = idea }

    var remainingPhotos: Int { max(0, Self.photoLimit - drafts.count) }
    var hasFailedPhotos: Bool { drafts.contains { $0.status == .failed } }
    var canSave: Bool { rating != nil && !isSaving }
    /// The review and every photo are on the server.
    var isFinished: Bool { saved != nil && drafts.allSatisfy { $0.status == .done } }

    func add(_ originals: [Data]) async {
        for data in originals {
            guard remainingPhotos > 0 else { break }
            guard let photo = await PhotoProcessor.process(data) else { unreadablePhotos += 1; continue }
            if remainingPhotos > 0 { drafts.append(Draft(photo: photo)) }
        }
    }

    func noteUnreadable() { unreadablePhotos += 1 }

    func remove(_ id: UUID) {
        guard !isSaving else { return }
        drafts.removeAll { $0.id == id && $0.status != .done }
    }

    /// Saves (or retries). `author` is me, or later the partner on this phone.
    func save(session: SessionStore, author: UUID? = nil) async {
        guard canSave, let rating, let me = session.profile?.id else { return }
        let author = author ?? me
        isSaving = true
        error = nil
        defer { isSaving = false }
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let saved {
                self.saved = try await session.apis.reviews.update(id: saved.id, rating: rating, body: body.isEmpty ? nil : body)
            } else {
                saved = try await create(NewReview(ideaId: idea.id, authorId: author, enteredById: me, rating: rating,
                                                   body: body.isEmpty ? nil : body), api: session.apis.reviews)
            }
        } catch {
            self.error = AppError(error)
            return
        }
        session.changes.invalidate(.reviews, .memories, .plan)
        await uploadPhotos(api: session.apis.reviews)
        session.changes.invalidate(.memories)
    }

    /// If an earlier try reached the server but its answer didn't reach us, update that review.
    private func create(_ review: NewReview, api: ReviewsAPI) async throws -> Review {
        do {
            return try await api.create(review)
        } catch AppError.conflict(let message) {
            guard let existing = try await api.reviews(ideaIds: [review.ideaId]).first(where: { $0.authorId == review.authorId })
            else { throw AppError.conflict(message: message) }
            return try await api.update(id: existing.id, rating: review.rating, body: review.body)
        }
    }

    private func uploadPhotos(api: ReviewsAPI) async {
        guard let review = saved else { return }
        for index in drafts.indices where drafts[index].status != .done {
            drafts[index].status = .uploading
            do {
                let draft = drafts[index]
                let path = draft.uploadedPath ?? PhotoProcessor.path(author: review.authorId, review: review.id)
                if draft.uploadedPath == nil {
                    try await api.upload(draft.photo.data, path: path)
                    drafts[index].uploadedPath = path
                }
                _ = try await api.addPhoto(NewReviewPhoto(reviewId: review.id, storagePath: path, width: draft.photo.width,
                                                          height: draft.photo.height, position: index))
                drafts[index].status = .done
            } catch {
                drafts[index].status = .failed
                self.error = AppError(error)
            }
        }
    }
}
