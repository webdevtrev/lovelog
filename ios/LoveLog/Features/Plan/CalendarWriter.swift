import EventKit
import Foundation

/// What goes on the calendar for a planned date.
struct CalendarEntry: Equatable, Sendable {
    static let length: TimeInterval = 2 * 60 * 60

    var title: String
    var start: Date
    var end: Date
    var location: String?
    var notes: String?

    /// nil until the idea has a date.
    init?(_ idea: Idea) {
        guard let start = idea.scheduledAt else { return nil }
        title = idea.title
        self.start = start
        end = start.addingTimeInterval(Self.length)
        location = [idea.placeName, idea.address].compactMap { $0 }.joined(separator: ", ")
        if location?.isEmpty == true { location = nil }
        notes = idea.description
    }
}

enum CalendarWriter {
    enum Outcome: Equatable { case added, denied, failed }

    /// Asks for write-only access: the app can add events but never read them.
    @MainActor static func add(_ entry: CalendarEntry) async -> Outcome {
        let store = EKEventStore()
        do {
            guard try await store.requestWriteOnlyAccessToEvents() else { return .denied }
            let event = EKEvent(eventStore: store)
            event.title = entry.title
            event.startDate = entry.start
            event.endDate = entry.end
            event.location = entry.location
            event.notes = entry.notes
            event.calendar = store.defaultCalendarForNewEvents
            try store.save(event, span: .thisEvent)
            return .added
        } catch {
            return .failed
        }
    }
}
