import Foundation
import Observation

/// Edit profile: name, handle and color. Picking the color your partner has swaps you both (the database does it).
@Observable @MainActor
final class EditProfileStore {
    private let session: SessionStore
    private var apis: APIs { session.apis }
    private let original: Profile

    var name: String
    var handle: String { didSet { if handle != oldValue { handleChanged() } } }
    var colorKey: String
    private(set) var handleStatus: HandleStatus
    /// The partner whose color you'd swap with, when paired.
    private(set) var partner: Profile?
    private(set) var isSaving = false
    private(set) var error: AppError?
    private var handleTask: Task<Void, Never>?

    init(session: SessionStore, profile: Profile) {
        self.session = session
        self.original = profile
        self.name = profile.name
        self.handle = profile.handle ?? ""
        self.colorKey = profile.color
        self.handleStatus = .available
    }

    func load() async {
        guard let couples = try? await apis.pairing.myCouples(),
              let couple = couples.first(where: { $0.status == .accepted }) else { return }
        let otherId = couple.inviterId == original.id ? couple.invitedId : couple.inviterId
        partner = try? await apis.profiles.profiles(ids: [otherId]).first
    }

    var hasChanges: Bool {
        name.trimmingCharacters(in: .whitespaces) != original.name
            || OnboardingStore.normalized(handle: handle) != (original.handle ?? "")
            || colorKey != original.color
    }

    var canSave: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty && hasChanges && !isSaving
            && (handleStatus == .available || handleStatus == .unknown)
    }

    /// Shown under the color cards when picking your partner's color.
    var swapNote: String? {
        guard let partner, colorKey != original.color, colorKey == partner.color else { return nil }
        return "Picking this swaps colors with \(partner.name) for both of you."
    }

    private func handleChanged() {
        handleTask?.cancel()
        let candidate = OnboardingStore.normalized(handle: handle)
        if candidate == (original.handle ?? "") { handleStatus = .available; return }
        guard !candidate.isEmpty else { handleStatus = .empty; return }
        guard OnboardingStore.isValid(handle: candidate) else { handleStatus = .invalid; return }
        handleStatus = .checking
        handleTask = Task {
            try? await Task.sleep(for: .milliseconds(400))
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

    /// Returns true when saved (the sheet closes).
    func save() async -> Bool {
        guard canSave else { return false }
        isSaving = true
        error = nil
        defer { isSaving = false }
        do {
            let trimmed = name.trimmingCharacters(in: .whitespaces)
            let candidate = OnboardingStore.normalized(handle: handle)
            let newName = trimmed != original.name ? trimmed : nil
            let newHandle = candidate != (original.handle ?? "") ? candidate : nil
            var saved = original
            if newName != nil || newHandle != nil {      // an empty update is not a valid request
                saved = try await apis.profiles.updateProfile(id: original.id, name: newName, handle: newHandle)
                session.adopt(saved)                     // saved is saved, even if the color call below fails
            }
            if colorKey != original.color {
                try await apis.profiles.setMyColor(colorKey)
                saved.color = colorKey
            }
            session.adopt(saved)
            await session.refresh()                     // a color pick may have swapped my partner's too
            return true
        } catch {
            let app = AppError(error)
            if case .conflict = app { handleStatus = .taken } else { self.error = app }
            return false
        }
    }
}
