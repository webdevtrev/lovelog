import Foundation
import Supabase

// One function per RPC or query. Stores call these; views never touch Supabase. Every function
// returns typed models and throws only `AppError`. The rule each RPC enforces lives in
// supabase/migrations (see docs/data-model.md), never here.

// MARK: - Auth

struct AuthAPI: Sendable {
    let client: SupabaseClient

    /// Exchanges Apple's ID token for a Supabase session. `rawNonce` is the unhashed value whose SHA-256 was
    /// sent to Apple. On the first sign-in the name Apple provided is kept in the auth user's metadata, because
    /// Apple never sends it again; onboarding prefills the name step from it.
    @discardableResult
    func signInWithApple(_ credential: AppleCredential, rawNonce: String) async throws -> UUID {
        try await client.perform {
            let session = try await client.auth.signInWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: credential.idToken, nonce: rawNonce)
            )
            if let name = credential.fullName, session.user.userMetadata["full_name"] == nil {
                var data: [String: AnyJSON] = ["full_name": .string(name)]
                if let given = credential.givenName { data["given_name"] = .string(given) }
                try await client.auth.update(user: UserAttributes(data: data))
            }
            return session.user.id
        }
    }

    /// Hands Apple's one-time authorization code to the `apple-token` Edge Function, which keeps the refresh token
    /// so account deletion can revoke it. Best effort: callers ignore failures.
    func storeAppleToken(authorizationCode: String) async throws {
        try await client.perform {
            try await client.functions.invoke("apple-token", options: FunctionInvokeOptions(body: ["authorizationCode": authorizationCode]))
        }
    }

    /// The name Apple gave on first sign-in, for prefilling onboarding.
    func appleProvidedName() async throws -> AppleName {
        try await client.perform {
            let user = try await client.auth.session.user
            return AppleName(given: user.userMetadata["given_name"]?.stringValue, full: user.userMetadata["full_name"]?.stringValue)
        }
    }

    /// Ends the session everywhere; if the server can't be reached (offline), still ends it on this phone.
    func signOut() async {
        do { try await client.auth.signOut() } catch { try? await client.auth.signOut(scope: .local) }
    }
}

// MARK: - Profiles and lookups

struct ProfileAPI: Sendable {
    let client: SupabaseClient

    func palette() async throws -> [PaletteColor] {
        try await client.perform { try await client.from("palette_colors").select().order("sort_order").execute().value }
    }

    func categories() async throws -> [IdeaCategory] {
        try await client.perform { try await client.from("categories").select().order("sort_order").execute().value }
    }

    /// The signed-in person's own profile, or nil before the name step has created it.
    func myProfile(authUserId: UUID) async throws -> Profile? {
        try await client.perform {
            let rows: [Profile] = try await client.from("profiles").select()
                .eq("auth_user_id", value: authUserId.uuidString).limit(1).execute().value
            return rows.first
        }
    }

    func profiles(ids: [UUID]) async throws -> [Profile] {
        try await client.perform {
            try await client.from("profiles").select().in("id", values: ids.map(\.uuidString)).execute().value
        }
    }

    /// Onboarding step 1: creates the profile with a default color (the color step sets the real one).
    func createProfile(authUserId: UUID, name: String, handle: String? = nil, onboardingStep: OnboardingStep = .name) async throws -> Profile {
        struct Insert: Encodable, Sendable { var authUserId: UUID; var name: String; var handle: String?; var color = "rose"; var onboardingStep: OnboardingStep }
        return try await client.perform {
            try await client.from("profiles").insert(Insert(authUserId: authUserId, name: name, handle: handle, onboardingStep: onboardingStep))
                .select().single().execute().value
        }
    }

    func updateProfile(id: UUID, name: String? = nil, handle: String? = nil, onboardingStep: OnboardingStep? = nil) async throws -> Profile {
        struct Update: Encodable, Sendable { var name: String?; var handle: String?; var onboardingStep: OnboardingStep? }
        return try await client.perform {
            try await client.from("profiles").update(Update(name: name, handle: handle, onboardingStep: onboardingStep))
                .eq("id", value: id.uuidString).select().single().execute().value
        }
    }

    func setMyColor(_ key: String) async throws {
        try await client.perform { _ = try await client.rpc("set_my_color", params: ["p_color": key]).execute() }
    }

    func handleAvailable(_ handle: String) async throws -> Bool {
        try await client.perform { try await client.rpc("handle_available", params: ["p_handle": handle]).execute().value }
    }
}

// MARK: - Pairing

struct PairingAPI: Sendable {
    let client: SupabaseClient

    func searchProfiles(_ query: String) async throws -> [ProfileHit] {
        try await client.perform { try await client.rpc("search_profiles", params: ["p_query": query]).execute().value }
    }

    /// Couples I'm part of in any state, including pending requests and the archive.
    func myCouples() async throws -> [Couple] {
        try await client.perform { try await client.from("couples").select("*,relationship_stage").order("created_at", ascending: false).execute().value }
    }

    @discardableResult
    func sendRequest(to profileId: UUID, claims placeholderId: UUID? = nil) async throws -> UUID {
        var built: RPCArgs = ["p_to": .uuid(profileId)]
        if let placeholderId { built["p_claims_placeholder"] = .uuid(placeholderId) }
        let args = built
        return try await client.perform { try await client.rpc("send_pair_request", params: args).execute().value }
    }

    func cancelRequest(_ coupleId: UUID) async throws {
        try await client.perform { _ = try await client.rpc("cancel_pair_request", params: ["p_couple": coupleId.uuidString.lowercased()]).execute() }
    }

    /// Returns the id of the couple that is now active (or the declined request).
    @discardableResult
    func respond(to coupleId: UUID, accept: Bool, keepMyColor: Bool = false, confirmOffer: Bool = false) async throws -> UUID {
        var built: RPCArgs = ["p_couple": .uuid(coupleId), "p_accept": .bool(accept), "p_keep_my_color": .bool(keepMyColor)]
        if confirmOffer { built["p_confirm_offer"] = .bool(true) }      // "yes, they're the partner on my phone"
        let args = built
        return try await client.perform { try await client.rpc("respond_pair_request", params: args).execute().value }
    }

    @discardableResult
    func addOfflinePartner(name: String) async throws -> UUID {
        try await client.perform { try await client.rpc("add_offline_partner", params: ["p_name": name]).execute().value }
    }

    func swapColors() async throws {
        try await client.perform { _ = try await client.rpc("swap_colors").execute() }
    }

    func endCouple() async throws {
        try await client.perform { _ = try await client.rpc("end_couple").execute() }
    }

    /// The three dates are calendar days, written whole: nil clears one.
    func updateDates(coupleId: UUID, datingSince: Date?, engagedOn: Date?, marriedOn: Date?) async throws {
        let values: [String: AnyJSON] = [
            "dating_since": DayDate.json(datingSince), "engaged_on": DayDate.json(engagedOn), "married_on": DayDate.json(marriedOn),
        ]
        try await client.perform { _ = try await client.from("couples").update(values).eq("id", value: coupleId.uuidString).execute() }
    }
}

// MARK: - Ideas

struct IdeasAPI: Sendable {
    let client: SupabaseClient

    /// Everything I can read: solo, couple (including the archive) and published ideas.
    func list() async throws -> [Idea] {
        try await client.perform { try await client.from("ideas").select().order("created_at", ascending: false).execute().value }
    }

    /// What belongs on my Plan tab: my solo ideas and my active couple's. Not the archive, not community posts.
    func plan(me: UUID, couple: UUID?) async throws -> [Idea] {
        let solo = "and(couple_id.is.null,creator_id.eq.\(me.uuidString.lowercased()))"
        let filter = couple.map { "couple_id.eq.\($0.uuidString.lowercased()),\(solo)" } ?? solo
        return try await client.perform {
            try await client.from("ideas").select().or(filter).order("created_at", ascending: false).execute().value
        }
    }

    /// Saves the whole edit sheet.
    func replace(id: UUID, _ edit: IdeaEdit) async throws -> Idea {
        try await client.perform {
            try await client.from("ideas").update(edit).eq("id", value: id.uuidString).select().single().execute().value
        }
    }

    /// Shows a surprise to the partner. One-way: the database refuses to hide a shared idea again.
    func reveal(id: UUID) async throws {
        try await client.perform {
            _ = try await client.from("ideas").update(IdeaUpdate(visibility: .shared)).eq("id", value: id.uuidString).execute()
        }
    }

    func ideas(ids: [UUID]) async throws -> [Idea] {
        try await client.perform { try await client.from("ideas").select().in("id", values: ids.map(\.uuidString)).execute().value }
    }

    /// Lived dates in my plan scope that I've reviewed, newest first, a page at a time, with the total.
    func memories(me: UUID, couple: UUID?, offset: Int, limit: Int) async throws -> (ideas: [Idea], total: Int) {
        let solo = "and(couple_id.is.null,creator_id.eq.\(me.uuidString.lowercased()))"
        let filter = couple.map { "couple_id.eq.\($0.uuidString.lowercased()),\(solo)" } ?? solo
        return try await client.perform {
            let response: PostgrestResponse<[Idea]> = try await client.from("ideas")
                .select("*,reviews!inner(author_id)", count: .exact)
                .eq("status", value: "completed").eq("reviews.author_id", value: me.uuidString).or(filter)
                .order("completed_at", ascending: false).order("id")
                .range(from: offset, to: offset + limit - 1).execute()
            return (response.value, response.count ?? response.value.count)
        }
    }

    /// My ideas that no couple shares.
    func solo(me: UUID) async throws -> [Idea] {
        try await client.perform {
            try await client.from("ideas").select().is("couple_id", value: nil).eq("creator_id", value: me.uuidString)
                .order("created_at", ascending: false).execute().value
        }
    }

    /// The lived dates of one couple, current or archived, newest first.
    func lived(couple: UUID) async throws -> [Idea] {
        try await client.perform {
            try await client.from("ideas").select().eq("couple_id", value: couple.uuidString).eq("status", value: "completed")
                .order("completed_at", ascending: false).execute().value
        }
    }

    func idea(id: UUID) async throws -> Idea {
        try await client.perform { try await client.from("ideas").select().eq("id", value: id.uuidString).single().execute().value }
    }

    func create(_ idea: NewIdea) async throws -> Idea {
        try await client.perform { try await client.from("ideas").insert(idea).select().single().execute().value }
    }

    func update(id: UUID, _ changes: IdeaUpdate) async throws -> Idea {
        try await client.perform {
            try await client.from("ideas").update(changes).eq("id", value: id.uuidString).select().single().execute().value
        }
    }

    func delete(id: UUID) async throws {
        try await client.perform { _ = try await client.from("ideas").delete().eq("id", value: id.uuidString).execute() }
    }

    /// "We did this". `completedAt` defaults to now on the server.
    func complete(id: UUID, at date: Date? = nil) async throws {
        var built: RPCArgs = ["p_idea": .uuid(id)]
        if let date { built["p_completed_at"] = .date(date) }
        let args = built
        try await client.perform { _ = try await client.rpc("complete_idea", params: args).execute() }
    }

    func shareWithPartner(id: UUID) async throws {
        try await client.perform { _ = try await client.rpc("share_idea_with_partner", params: ["p_idea": id.uuidString.lowercased()]).execute() }
    }
}

// MARK: - Reviews and photos

struct ReviewsAPI: Sendable {
    let client: SupabaseClient

    func pending() async throws -> [PendingReview] {
        try await client.perform { try await client.from("pending_reviews").select().execute().value }
    }

    /// Who has reviewed these dates of mine, including a partner whose review I can't read yet.
    func reviewedBy(ideaIds: [UUID]) async throws -> [ReviewMarker] {
        let args: RPCArgs = ["p_ideas": .uuids(ideaIds)]
        return try await client.perform { try await client.rpc("reviewed_by", params: args).execute().value }
    }

    /// Reviews I'm allowed to read; a partner's appears only after I've saved mine.
    func reviews(ideaIds: [UUID]) async throws -> [Review] {
        try await client.perform {
            try await client.from("reviews").select().in("idea_id", values: ideaIds.map(\.uuidString)).execute().value
        }
    }

    func create(_ review: NewReview) async throws -> Review {
        try await client.perform { try await client.from("reviews").insert(review).select().single().execute().value }
    }

    func update(id: UUID, rating: Int, body: String?) async throws -> Review {
        struct Update: Encodable, Sendable { var rating: Int; var body: String? }
        return try await client.perform {
            try await client.from("reviews").update(Update(rating: rating, body: body))
                .eq("id", value: id.uuidString).select().single().execute().value
        }
    }

    func delete(id: UUID) async throws {
        try await client.perform { _ = try await client.from("reviews").delete().eq("id", value: id.uuidString).execute() }
    }

    func photos(reviewIds: [UUID]) async throws -> [ReviewPhoto] {
        try await client.perform {
            try await client.from("review_photos").select().in("review_id", values: reviewIds.map(\.uuidString))
                .order("position").execute().value
        }
    }

    /// Puts a processed JPEG in the private bucket. Files are never overwritten.
    func upload(_ jpeg: Data, path: String) async throws {
        try await client.perform {
            _ = try await client.storage.from("review-photos").upload(path, data: jpeg, options: FileOptions(contentType: "image/jpeg"))
        }
    }

    /// Short-lived URLs for private photos. A path that can't be signed is simply missing from the result.
    func signedURLs(paths: [String]) async -> [String: URL] {
        await withTaskGroup(of: (String, URL?).self) { group in
            for path in paths {
                group.addTask { (path, try? await client.storage.from("review-photos").createSignedURL(path: path, expiresIn: 3600)) }
            }
            return await group.reduce(into: [:]) { result, pair in result[pair.0] = pair.1 }
        }
    }

    func addPhoto(_ photo: NewReviewPhoto) async throws -> ReviewPhoto {
        try await client.perform { try await client.from("review_photos").insert(photo).select().single().execute().value }
    }

    func removePhoto(id: UUID) async throws {
        try await client.perform { _ = try await client.from("review_photos").delete().eq("id", value: id.uuidString).execute() }
    }

    /// Lets my partner include this photo when they publish the memory (or takes it back). Only the author can:
    /// a row the database won't change comes back empty, which throws.
    func setShareable(photoId: UUID, _ shareable: Bool) async throws {
        try await client.perform {
            _ = try await client.from("review_photos").update(["shareable": shareable])
                .eq("id", value: photoId.uuidString).select("id").single().execute()
        }
    }
}

// MARK: - Community

struct CommunityAPI: Sendable {
    let client: SupabaseClient

    func publish(ideaId: UUID, photoIds: [UUID]) async throws {
        let args: RPCArgs = ["p_idea": .uuid(ideaId), "p_photo_ids": .uuids(photoIds)]
        try await client.perform { _ = try await client.rpc("publish_idea", params: args).execute() }
    }

    func unpublish(ideaId: UUID) async throws {
        try await client.perform { _ = try await client.rpc("unpublish_idea", params: ["p_idea": ideaId.uuidString.lowercased()]).execute() }
    }

    func discover(near: GeoPoint? = nil, radiusMeters: Double? = nil, category: String? = nil, limit: Int = 30, offset: Int = 0) async throws -> [DiscoverIdea] {
        var built: RPCArgs = ["p_limit": .integer(limit), "p_offset": .integer(offset)]
        if let near { built["p_near"] = .string(near.ewkt) }
        if let radiusMeters { built["p_radius_m"] = .double(radiusMeters) }
        if let category { built["p_category"] = .string(category) }
        let args = built
        return try await client.perform { try await client.rpc("discover_ideas", params: args).execute().value }
    }

    /// The published picks of these ideas, in the order they were chosen.
    func sharedPhotos(ideaIds: [UUID]) async throws -> [SharedPhotoRow] {
        try await client.perform {
            try await client.from("idea_shared_photos").select("idea_id,position,review_photos(id,storage_path)")
                .in("idea_id", values: ideaIds.map(\.uuidString)).order("position").execute().value
        }
    }

    /// nil when the idea isn't visible to me.
    func stats(ideaId: UUID) async throws -> CommunityStats? {
        try await client.perform {
            let rows: [CommunityStats] = try await client.rpc("community_stats", params: ["p_idea": ideaId.uuidString.lowercased()]).execute().value
            return rows.first
        }
    }

    @discardableResult
    func addToMyPlans(sourceId: UUID) async throws -> UUID {
        try await client.perform { try await client.rpc("add_to_my_plans", params: ["p_source": sourceId.uuidString.lowercased()]).execute().value }
    }

    func recordView(ideaId: UUID) async throws {
        try await client.perform { _ = try await client.rpc("record_idea_view", params: ["p_idea": ideaId.uuidString.lowercased()]).execute() }
    }

    func report(_ report: NewReport) async throws {
        try await client.perform { _ = try await client.from("reports").insert(report).execute() }
    }

    func blockOwners(ofIdea ideaId: UUID) async throws {
        try await client.perform { _ = try await client.rpc("block_idea_owners", params: ["p_idea": ideaId.uuidString.lowercased()]).execute() }
    }

    func blocks() async throws -> [Block] {
        try await client.perform { try await client.from("blocks").select().execute().value }
    }

    func unblock(profileId: UUID) async throws {
        try await client.perform { _ = try await client.from("blocks").delete().eq("blocked_id", value: profileId.uuidString).execute() }
    }
}

// MARK: - Account

struct AccountAPI: Sendable {
    let client: SupabaseClient

    /// Deletes the signed-in person's account. The `delete-account` Edge Function revokes the Apple token first
    /// (and refuses to delete if Apple can't be reached, so the person can retry), then runs `delete_my_account()`.
    func deleteMyAccount() async throws {
        try await client.perform { try await client.functions.invoke("delete-account") }
    }
}

/// Everything a store may need, built from one client.
struct APIs: Sendable {
    let auth: AuthAPI
    let profiles: ProfileAPI
    let pairing: PairingAPI
    let ideas: IdeasAPI
    let reviews: ReviewsAPI
    let community: CommunityAPI
    let account: AccountAPI

    init(client: SupabaseClient) {
        auth = .init(client: client)
        profiles = .init(client: client)
        pairing = .init(client: client)
        ideas = .init(client: client)
        reviews = .init(client: client)
        community = .init(client: client)
        account = .init(client: client)
    }
}
