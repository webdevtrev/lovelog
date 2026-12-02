import Foundation

// Mirrors the Postgres enums in supabase/migrations. Raw values are the database labels.

enum CoupleStatus: String, Codable, Sendable, CaseIterable {
    case pending, accepted, declined, cancelled, ended
}

enum IdeaStatus: String, Codable, Sendable, CaseIterable {
    case idea, completed
}

enum IdeaVisibility: String, Codable, Sendable, CaseIterable {
    /// Only the creator sees it, until it is completed (a "surprise date").
    case `private`
    case shared
}

enum OnboardingStep: String, Codable, Sendable, CaseIterable {
    case name, color, pair, done
}

enum ReportReason: String, Codable, Sendable, CaseIterable {
    case inappropriatePhotos = "inappropriate_photos"
    case spam, unsafe, harassment, other
}

enum ReportStatus: String, Codable, Sendable, CaseIterable {
    case open, actioned, dismissed
}
