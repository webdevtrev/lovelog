import Foundation
import Observation

/// The new / edit idea sheet.
@Observable @MainActor
final class IdeaEditorStore {
    var title: String
    var details: String
    var category: String?
    var place: PickedPlace?
    var hasDate: Bool
    var date: Date
    /// New ideas only: hidden from my partner until I reveal it or we live it.
    var isSurprise = false
    private(set) var categories: [IdeaCategory] = []
    private(set) var isSaving = false
    private(set) var error: AppError?

    /// nil when creating.
    let editing: Idea?

    init(editing: Idea? = nil, now: Date = .now) {
        self.editing = editing
        title = editing?.title ?? ""
        details = editing?.description ?? ""
        category = editing?.category
        place = editing?.placeName.map { PickedPlace(name: $0, address: editing?.address, location: editing?.location) }
        hasDate = editing?.scheduledAt != nil
        date = editing?.scheduledAt ?? Self.defaultDate(after: now)
    }

    /// Tomorrow at 7 in the evening.
    static func defaultDate(after now: Date, calendar: Calendar = .current) -> Date {
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now
        return calendar.date(bySettingHour: 19, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var trimmedDetails: String? {
        let text = details.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
    var canSave: Bool { !trimmedTitle.isEmpty && !isSaving }

    func loadCategories(_ api: ProfileAPI) async {
        if let rows = try? await api.categories() { categories = rows.filter(\.isActive) }
    }

    /// A new idea goes to my couple when I have one, otherwise it's solo.
    func newIdea(creator: UUID, couple: UUID?) -> NewIdea {
        NewIdea(creatorId: creator, coupleId: couple, title: trimmedTitle, description: trimmedDetails, category: category,
                placeName: place?.name, address: place?.address, location: place?.location, scheduledAt: hasDate ? date : nil,
                visibility: isSurprise && couple != nil ? .private : .shared)
    }

    var edit: IdeaEdit {
        IdeaEdit(title: trimmedTitle, description: trimmedDetails, category: category, placeName: place?.name,
                 address: place?.address, location: place?.location, scheduledAt: hasDate ? date : nil)
    }

    /// Returns the saved idea, or nil with `error` set.
    func save(session: SessionStore) async -> Idea? {
        guard canSave, let me = session.profile else { return nil }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            let saved: Idea
            if let editing {
                saved = try await session.apis.ideas.replace(id: editing.id, edit)
            } else {
                saved = try await session.apis.ideas.create(newIdea(creator: me.id, couple: session.couple?.id))
            }
            session.changes.invalidate(.plan)
            if saved.status == .completed { session.changes.invalidate(.reviews, .memories) }
            return saved
        } catch {
            self.error = AppError(error)
            return nil
        }
    }
}
