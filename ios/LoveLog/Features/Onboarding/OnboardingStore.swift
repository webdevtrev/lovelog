import Foundation
import Observation

/// What the handle field is telling the person.
enum HandleStatus: Equatable { case empty, invalid, checking, available, taken, unknown }

/// The result shown on the last onboarding screen.
enum PairOutcome: Equatable {
    case skipped
    case requested(name: String)
    case onThisPhone(name: String)
}

/// Name → handle → color → pair. Each step is saved as it completes, so killing the app resumes at the same step.
@Observable @MainActor
final class OnboardingStore {
    private let session: SessionStore
    private var apis: APIs { session.apis }

    private(set) var step: OnboardingStep
    /// Set once the pair step is finished; the "all set" screen shows until "Start planning".
    private(set) var outcome: PairOutcome?
    var name = ""
    var handle = ""
    var colorKey: String
    private(set) var handleStatus: HandleStatus = .empty
    var query = "" { didSet { if query != oldValue { searchTask?.cancel(); searchTask = Task { await search() } } } }
    private(set) var hits: [ProfileHit] = []
    var selected: ProfileHit?
    var partnerName = ""
    private(set) var isWorking = false
    private(set) var error: AppError?
    private var handleTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?
    private var handleEdited = false
    private var lastSuggestion = ""

    init(session: SessionStore, profile: Profile?) {
        self.session = session
        self.step = profile?.onboardingStep ?? .name
        self.name = profile?.name ?? ""
        self.handle = profile?.handle ?? ""
        self.colorKey = profile?.color ?? PersonColor.rose.key
        self.handleEdited = profile?.handle != nil
        if profile != nil, !handle.isEmpty { handleStatus = .available }
    }

    /// Prefills the first name from what Apple gave on first sign-in (it never sends it again).
    func prefill() async {
        guard step == .name, name.isEmpty else { return }
        if let apple = try? await apis.auth.appleProvidedName() { name = apple.firstName }
        suggestHandle()
    }

    // MARK: Step 1: name + handle

    static func normalized(handle: String) -> String { handle.lowercased().trimmingCharacters(in: .whitespaces).trimmingPrefix("@").description }

    static func isValid(handle: String) -> Bool {
        handle.range(of: "^[a-z0-9._]{2,30}$", options: .regularExpression) != nil
    }

    /// Suggests a handle from the name until the person types their own.
    func nameChanged() {
        if !handleEdited { suggestHandle() }
    }

    func handleChanged() {
        if handle != lastSuggestion { handleEdited = true }   // our own suggestion echoing back isn't the person typing
        checkHandle()
    }

    private func suggestHandle() {
        let folded = name.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        let suggestion = String(folded.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(30))
        lastSuggestion = suggestion
        handle = suggestion
        checkHandle()
    }

    private func checkHandle() {
        handleTask?.cancel()
        let candidate = Self.normalized(handle: handle)
        guard !candidate.isEmpty else { handleStatus = .empty; return }
        guard Self.isValid(handle: candidate) else { handleStatus = .invalid; return }
        handleStatus = .checking
        handleTask = Task {
            try? await Task.sleep(for: .milliseconds(400))   // debounce typing
            guard !Task.isCancelled else { return }
            do {
                let free = try await apis.profiles.handleAvailable(candidate)
                guard !Task.isCancelled else { return }
                handleStatus = free ? .available : .taken
            } catch {
                guard !Task.isCancelled else { return }
                handleStatus = .unknown
            }
        }
    }

    var canContinueFromName: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && (handleStatus == .available || handleStatus == .unknown) && !isWorking
    }

    func continueFromName() async {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let candidate = Self.normalized(handle: handle)
        guard !trimmed.isEmpty, Self.isValid(handle: candidate) else { return }
        await run {
            let saved: Profile
            if let existing = self.session.profile {
                saved = try await self.apis.profiles.updateProfile(id: existing.id, name: trimmed, handle: candidate, onboardingStep: .color)
            } else {
                guard let userId = self.session.client.auth.currentUser?.id else { throw AppError.notAllowed }
                saved = try await self.apis.profiles.createProfile(authUserId: userId, name: trimmed, handle: candidate, onboardingStep: .color)
            }
            self.colorKey = saved.color
            self.step = .color
            self.session.adopt(saved)
        } onConflict: {
            self.handleStatus = .taken   // someone took it between the check and the save
        }
    }

    // MARK: Step 2: color

    func continueFromColor() async {
        guard let profile = session.profile else { return }
        await run {
            try await self.apis.profiles.setMyColor(self.colorKey)
            let saved = try await self.apis.profiles.updateProfile(id: profile.id, onboardingStep: .pair)
            self.step = .pair
            self.session.adopt(saved)
        }
    }

    // MARK: Step 3: pair (three exits)

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        selected = nil
        guard q.count >= 2 else { hits = []; return }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        hits = (try? await apis.pairing.searchProfiles(q)) ?? []
    }

    func sendRequest() async {
        guard let selected else { return }
        await run {
            try await self.apis.pairing.sendRequest(to: selected.id)
            self.outcome = .requested(name: selected.name)
        }
    }

    func addOnThisPhone() async {
        let trimmed = partnerName.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        await run {
            try await self.apis.pairing.addOfflinePartner(name: trimmed)
            self.outcome = .onThisPhone(name: trimmed)
        }
    }

    func skipPairing() { outcome = .skipped }

    /// "Start planning": the only place onboarding is marked done.
    func finish() async {
        guard let profile = session.profile else { return }
        await run {
            let saved = try await self.apis.profiles.updateProfile(id: profile.id, onboardingStep: .done)
            self.session.adopt(saved)
        }
    }

    // MARK: Helpers

    private func run(_ work: @escaping () async throws -> Void, onConflict: (() -> Void)? = nil) async {
        guard !isWorking else { return }        // a second tap before the button disables
        isWorking = true
        error = nil
        defer { isWorking = false }
        do { try await work() } catch {
            let app = AppError(error)
            if case .conflict = app, let onConflict { onConflict() } else { self.error = app }
        }
    }
}
