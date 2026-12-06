import Foundation
import Observation
import Nuke
import Supabase

/// Where the app should be, decided from the session and the profile. Pure, so it is easy to test.
enum SessionPhase: Equatable {
    /// Restoring the saved session (a brief splash, never a stuck spinner: it ends in one of the others).
    case launching
    case signedOut
    /// Signed in, but the profile is missing or onboarding isn't finished. Resumes at `profile.onboardingStep`.
    case onboarding(Profile?)
    case ready(Profile)
    /// The session or profile couldn't be loaded (usually offline). Offers a retry.
    case failed(AppError)

    static func route(hasSession: Bool, profile: Profile?) -> SessionPhase {
        guard hasSession else { return .signedOut }
        guard let profile, profile.onboardingStep == .done else { return .onboarding(profile) }
        return .ready(profile)
    }
}

/// The only global state: who is signed in and which screen family they belong in. Everything else is
/// per-feature store state. Sign-out and account deletion both end here, so they route through `RootView`.
@Observable @MainActor
final class SessionStore {
    private(set) var phase: SessionPhase = .launching
    /// Rows of `palette_colors`, so a color added in the database shows up without an app update.
    private(set) var palette: [PaletteColor] = []
    /// The accepted couple, if any. nil means solo, but only once `isRelationshipKnown`.
    private(set) var couple: Couple?
    /// The other person in `couple`, whether they have an account or live on this phone.
    private(set) var partner: Profile?
    /// False until the couple has been loaded. Unknown is never treated as solo: a paired person's idea
    /// saved as solo would never reach their partner.
    private(set) var isRelationshipKnown = false
    private(set) var relationshipError: AppError?
    /// Past partners looked up for the archive, so their names and colors can be drawn.
    private(set) var others: [UUID: Profile] = [:]
    /// While a pairing sheet is up it handles the "share past ideas" step itself.
    var isPairingSheetOpen = false
    /// What mutations have made stale. Replaced on sign-out so nothing carries over.
    private(set) var changes = ChangeLog()

    let client: SupabaseClient
    let apis: APIs
    private var authTask: Task<Void, Never>?

    init(client: SupabaseClient) {
        self.client = client
        self.apis = APIs(client: client)
    }

    /// The real app's store. A debug launch with `-uiTestUser <handle>` uses in-memory auth storage instead of the Keychain.
    static func makeDefault() -> SessionStore {
        #if DEBUG
        if DebugSignIn.requestedHandle != nil { return SessionStore(client: Backend.makeClient(authStorage: MemoryAuthStorage())) }
        #endif
        return SessionStore(client: Backend.makeClient())
    }

    var profile: Profile? {
        switch phase {
        case .ready(let profile): profile
        case .onboarding(let profile): profile
        default: nil
        }
    }

    /// The signed-in person's color: primary buttons, links and the active tab use it.
    var personColor: PersonColor { PersonColor.named(profile?.color ?? PersonColor.rose.key, palette: palette) }

    /// The partner when they live "on this phone".
    var offlinePartner: Profile? { partner?.managedBy != nil && partner?.managedBy == profile?.id ? partner : nil }

    /// The partner an idea can be kept a surprise from: one with their own account. Solo there's nobody to
    /// surprise, and a partner "on this phone" shares the screen.
    var surprisePartner: Profile? {
        guard couple != nil, let partner, !partner.isPhoneOnly else { return nil }
        return partner
    }

    /// Looks up me or my partner by id, so colors and names always come from profiles.
    func person(_ id: UUID) -> Profile? { [profile, partner].compactMap { $0 }.first { $0.id == id } ?? others[id] }

    func remember(_ profiles: [Profile]) { for profile in profiles { others[profile.id] = profile } }

    /// Reloads my profile and the relationship after anything that may have changed them: a pairing or color
    /// call, pull-to-refresh, coming back to the app. Offline, whatever was on screen stays.
    func refresh() async {
        guard case .ready(let current) = phase else { return }
        if let fresh = try? await apis.profiles.myProfile(authUserId: current.authUserId ?? UUID()), profile?.id == fresh.id {
            if fresh.color != current.color { changes.invalidate(.plan, .reviews, .memories) }
            phase = .ready(fresh)
        }
        await refreshRelationship()
    }

    /// Reloads the couple and partner. On failure the last answer is kept; with no answer yet,
    /// `relationshipError` says why.
    func refreshRelationship() async {
        guard let me = profile else { return }
        do {
            try await loadRelationship(me: me.id)
        } catch {
            if !isRelationshipKnown { relationshipError = AppError(error) }
        }
    }

    private func loadRelationship(me: UUID) async throws {
        let active = try await apis.pairing.myCouples().first { $0.status == .accepted }
        var other: Profile?
        if let active { other = try await apis.profiles.profiles(ids: [active.partnerId(of: me)]).first }
        if let current = profile?.id, current != me { return }       // switched while loading
        guard client.auth.currentUser != nil else { return }        // signed out while loading
        // A claim keeps the couple but changes who the partner is, and a color swap repaints cards.
        if isRelationshipKnown, couple?.id != active?.id || partner?.id != other?.id || partner?.color != other?.color {
            changes.invalidate(.plan, .reviews, .memories)
        }
        couple = active
        partner = other
        isRelationshipKnown = true
        relationshipError = nil
    }

    func start() async {
        observeAuth()
        await restore()
    }

    /// Restores the saved session and loads the profile. Also the retry after a failure.
    func restore() async {
        phase = .launching
        do {
            #if DEBUG
            if let handle = DebugSignIn.requestedHandle, client.auth.currentSession == nil {
                _ = try await DebugSignIn.signIn(client, handle: handle)
            }
            #endif
            let user = try await client.auth.session.user
            await load(authUserId: user.id)
        } catch AuthError.sessionMissing {
            phase = .signedOut
        } catch {
            phase = .failed(AppError(error))
        }
    }

    /// Returns nil on success (or when the person cancelled Apple's sheet), else what went wrong.
    func signInWithApple(_ credential: AppleCredential, rawNonce: String) async -> AppError? {
        do {
            let userId = try await apis.auth.signInWithApple(credential, rawNonce: rawNonce)
            await load(authUserId: userId)
            if let code = credential.authorizationCode {
                Task { [apis] in try? await apis.auth.storeAppleToken(authorizationCode: code) }   // best effort, never blocks sign-in
            }
            return nil
        } catch {
            return AppError(error)
        }
    }

    /// Takes a profile an API call just returned (onboarding steps, edit profile) without another round trip.
    func adopt(_ profile: Profile) {
        phase = SessionPhase.route(hasSession: true, profile: profile)
    }

    func reloadProfile() async {
        guard let id = client.auth.currentUser?.id else { return }
        await load(authUserId: id)
    }

    func signOut() async {
        await apis.auth.signOut()
        clearLocalData()
        phase = .signedOut
    }

    /// Deletes the account on the server (Apple token revoked first), then clears this phone. Returns nil on success.
    func deleteAccount() async -> AppError? {
        do {
            try await apis.account.deleteMyAccount()
        } catch {
            return AppError(error)
        }
        await apis.auth.signOut()
        clearLocalData()
        phase = .signedOut
        return nil
    }

    /// Nothing of the previous person may survive on the phone: the palette, cached photos and URL responses.
    /// (The Keychain session is removed by sign-out itself.)
    private func clearLocalData() {
        palette = []
        couple = nil
        partner = nil
        isRelationshipKnown = false
        relationshipError = nil
        others = [:]
        isPairingSheetOpen = false
        changes = ChangeLog()
        ImagePipeline.shared.cache.removeAll()
        URLCache.shared.removeAllCachedResponses()
    }

    private func load(authUserId: UUID) async {
        do {
            let profile = try await apis.profiles.myProfile(authUserId: authUserId)
            if palette.isEmpty { palette = (try? await apis.profiles.palette()) ?? [] }
            let next = SessionPhase.route(hasSession: true, profile: profile)
            if case .ready(let ready) = next { try await loadRelationship(me: ready.id) }     // before the tabs show
            phase = next
        } catch {
            phase = .failed(AppError(error))
        }
    }

    /// A session that ends elsewhere (account deleted, token revoked) sends the person back to the welcome screen.
    private func observeAuth() {
        guard authTask == nil else { return }
        authTask = Task { [weak self, client] in
            for await (event, _) in client.auth.authStateChanges where event == .signedOut {
                await self?.handleSignedOut()
            }
        }
    }

    private func handleSignedOut() {
        clearLocalData()
        phase = .signedOut
    }
}
