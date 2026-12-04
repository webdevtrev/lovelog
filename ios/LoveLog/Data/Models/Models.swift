import Foundation

// Codable mirrors of the tables and RPC results. Property names are camelCase; the client's
// decoder converts snake_case column names. A contract test (LoveLogTests/ContractTests)
// decodes every one of these from the seeded local database, so schema drift fails CI.

struct PaletteColor: Codable, Sendable, Hashable, Identifiable {
    var key: String
    var label: String
    var hex: String
    var sortOrder: Int
    var isActive: Bool
    var id: String { key }
}

struct IdeaCategory: Codable, Sendable, Hashable, Identifiable {
    var key: String
    var label: String
    var sortOrder: Int
    var isActive: Bool
    var id: String { key }
}

struct Profile: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var authUserId: UUID?
    /// Set only for a partner on this phone.
    var managedBy: UUID?
    var name: String
    var handle: String?
    var color: String
    var onboardingStep: OnboardingStep
    var archived: Bool
    var deletedAt: Date?
    var suspendedAt: Date?
    var createdAt: Date
    var updatedAt: Date

    var isPhoneOnly: Bool { managedBy != nil }
    var isDeleted: Bool { deletedAt != nil }
}

struct Couple: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var inviterId: UUID
    var invitedId: UUID
    var status: CoupleStatus
    var claimsPlaceholderId: UUID?
    var datingSince: Date?
    var engagedOn: Date?
    var marriedOn: Date?
    var requestedAt: Date
    var respondedAt: Date?
    var endedAt: Date?
    var createdAt: Date
    var updatedAt: Date
    /// The database's `relationship_stage()`, when asked for.
    var relationshipStage: String?

    func partnerId(of me: UUID) -> UUID { inviterId == me ? invitedId : inviterId }
}

struct Idea: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var creatorId: UUID
    /// nil means a solo idea.
    var coupleId: UUID?
    var title: String
    var description: String?
    var category: String?
    var placeName: String?
    var address: String?
    var location: GeoPoint?
    var status: IdeaStatus
    var scheduledAt: Date?
    var completedAt: Date?
    var completedBy: UUID?
    var visibility: IdeaVisibility
    var sharedAt: Date?
    var sharedBy: UUID?
    var originIdeaId: UUID?
    var hiddenAt: Date?
    var hiddenReason: String?
    var createdAt: Date
    var updatedAt: Date

    var isPublished: Bool { sharedAt != nil }
}

/// Columns a person may set when creating an idea (everything else is database-controlled).
struct NewIdea: Encodable, Sendable {
    var creatorId: UUID
    var coupleId: UUID?
    var title: String
    var description: String?
    var category: String?
    var placeName: String?
    var address: String?
    var location: GeoPoint?
    var scheduledAt: Date?
    var visibility: IdeaVisibility = .shared
}

/// Columns a person may edit on an existing idea. Nil means "leave alone".
struct IdeaUpdate: Encodable, Sendable {
    var title: String?
    var description: String?
    var category: String?
    var placeName: String?
    var address: String?
    var location: GeoPoint?
    var scheduledAt: Date?
    var visibility: IdeaVisibility?
}

/// Everything the edit sheet owns, written as a whole: a nil clears the column.
struct IdeaEdit: Encodable, Sendable {
    var title: String
    var description: String?
    var category: String?
    var placeName: String?
    var address: String?
    var location: GeoPoint?
    var scheduledAt: Date?

    private enum CodingKeys: String, CodingKey { case title, description, category, placeName, address, location, scheduledAt }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(title, forKey: .title)
        try container.encode(description, forKey: .description)
        try container.encode(category, forKey: .category)
        try container.encode(placeName, forKey: .placeName)
        try container.encode(address, forKey: .address)
        try container.encode(location, forKey: .location)
        try container.encode(scheduledAt, forKey: .scheduledAt)
    }
}

struct Review: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var ideaId: UUID
    var authorId: UUID
    /// Whose phone it was written on; differs from `authorId` for a partner on this phone.
    var enteredById: UUID
    var rating: Int
    var body: String?
    var createdAt: Date
    var updatedAt: Date

    var wasWrittenOnAnotherPhone: Bool { authorId != enteredById }
}

struct NewReview: Encodable, Sendable {
    var ideaId: UUID
    var authorId: UUID
    var enteredById: UUID
    var rating: Int
    var body: String?
}

struct ReviewPhoto: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var reviewId: UUID
    var storagePath: String
    var width: Int?
    var height: Int?
    var position: Int
    /// The author allows a partner to include this photo when publishing.
    var shareable: Bool
    var createdAt: Date
}

struct NewReviewPhoto: Encodable, Sendable {
    var reviewId: UUID
    var storagePath: String
    var width: Int?
    var height: Int?
    var position: Int
}

struct IdeaSharedPhoto: Codable, Sendable, Hashable {
    var ideaId: UUID
    var photoId: UUID
    var position: Int
}

/// A published pick with the file it points at.
struct SharedPhotoRow: Codable, Sendable, Hashable {
    struct File: Codable, Sendable, Hashable { var id: UUID; var storagePath: String }
    var ideaId: UUID
    var position: Int
    var reviewPhotos: File?
}

/// A row of the `pending_reviews` view: someone who still owes a review.
struct PendingReview: Codable, Sendable, Hashable, Identifiable {
    var ideaId: UUID
    var reviewerId: UUID
    var completedAt: Date?
    var id: String { "\(ideaId)-\(reviewerId)" }
}

/// A row of `reviewed_by()`: the fact that someone has reviewed, nothing about what they said.
struct ReviewMarker: Codable, Sendable, Hashable {
    var ideaId: UUID
    var authorId: UUID
}

struct CommunityStats: Codable, Sendable, Hashable {
    var addedCount: Int
    var completedCount: Int
    var viewCount: Int
    var avgRating: Double?
    var ratingCount: Int
}

/// A row of `discover_ideas()`.
struct DiscoverIdea: Codable, Sendable, Hashable, Identifiable {
    var ideaId: UUID
    var title: String
    var category: String?
    var placeName: String?
    var location: GeoPoint?
    var distanceM: Double?
    var sharedAt: Date
    var sharedBy: UUID?
    var avgRating: Double?
    var id: UUID { ideaId }
}

/// A row of `search_profiles()`.
struct ProfileHit: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var handle: String
    var color: String
}

struct Block: Codable, Sendable, Hashable {
    var blockerId: UUID
    var blockedId: UUID
    var createdAt: Date
}

struct Report: Codable, Sendable, Hashable, Identifiable {
    var id: UUID
    var ideaId: UUID
    var reporterId: UUID
    var reason: ReportReason
    var note: String?
    var status: ReportStatus
    var createdAt: Date
    var resolvedAt: Date?
}

struct NewReport: Encodable, Sendable {
    var ideaId: UUID
    var reporterId: UUID
    var reason: ReportReason
    var note: String?
}
