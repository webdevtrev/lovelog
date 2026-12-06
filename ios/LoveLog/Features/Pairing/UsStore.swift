import Foundation
import Observation

struct PairRequest: Identifiable, Equatable, Sendable {
    var couple: Couple
    /// The other person in the request.
    var other: Profile
    /// They have been logging dates with me on their phone: accepting makes that profile mine.
    var isClaim = false
    /// The partner on *my* phone that they're asking to become. Accepting needs me to confirm it's them.
    var offer: Profile?
    var id: UUID { couple.id }
}

/// A request that didn't go out, shown next to the Send button that was tapped.
struct SendFailure: Equatable, Sendable {
    var recipient: UUID
    var message: String
}

struct UsState: Equatable, Sendable {
    var incoming: [PairRequest] = []
    var outgoing: [PairRequest] = []
    /// Lived dates of the current couple.
    var datesLived = 0
    var hasPastRelationships = false
}

/// The relationship half of the Us tab, and every call that changes who I'm paired with.
@Observable @MainActor
final class UsStore {
    private(set) var state: Loadable<UsState> = .idle
    private(set) var isWorking = false
    private(set) var message: String?
    private(set) var sendFailure: SendFailure?

    func clearMessage() { message = nil; sendFailure = nil }

    func load(session: SessionStore) async {
        guard let me = session.profile?.id else { return }
        if state.value == nil { state = .loading }
        do {
            let couples = try await session.apis.pairing.myCouples()
            let pending = couples.filter { $0.status == .pending && ($0.inviterId == me || $0.invitedId == me) }
            // A claim names a phone profile. If it appears in my own couples it's mine (they're offering to be
            // that person, while it's still my partner); otherwise it's theirs and they're claiming me.
            func myCouple(with placeholder: UUID) -> Couple? {
                couples.first { $0.status != .pending && ($0.inviterId == placeholder || $0.invitedId == placeholder) }
            }
            let offered = pending.compactMap(\.claimsPlaceholderId).filter { myCouple(with: $0)?.status == .accepted }
            let ids = pending.map { $0.partnerId(of: me) } + offered
            let people = ids.isEmpty ? [] : try await session.apis.profiles.profiles(ids: ids)
            let requests = pending.compactMap { couple -> PairRequest? in
                guard let other = people.first(where: { $0.id == couple.partnerId(of: me) }) else { return nil }
                let claim = couple.claimsPlaceholderId
                return PairRequest(couple: couple, other: other,
                                   isClaim: claim.map { myCouple(with: $0) == nil } ?? false,
                                   offer: couple.invitedId == me ? people.first { $0.id == claim && offered.contains($0.id) } : nil)
            }
            var next = UsState(incoming: requests.filter { $0.couple.invitedId == me },
                               outgoing: requests.filter { $0.couple.inviterId == me })
            next.hasPastRelationships = couples.contains { $0.isPast(for: me) }
            if let couple = couples.first(where: { $0.status == .accepted }) {
                next.datesLived = try await session.apis.ideas.lived(couple: couple.id).count
            }
            state = .loaded(next)
        } catch {
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }

    func refresh(session: SessionStore) async {
        await session.refresh()
        await load(session: session)
    }

    func send(to id: UUID, handle: String? = nil, claiming placeholder: UUID? = nil, session: SessionStore) async -> Bool {
        await act(session, recipient: (id, handle)) { try await session.apis.pairing.sendRequest(to: id, claims: placeholder) }
    }

    func cancel(_ request: PairRequest, session: SessionStore) async -> Bool {
        await act(session) { try await session.apis.pairing.cancelRequest(request.id) }
    }

    func respond(_ request: PairRequest, accept: Bool, keepMyColor: Bool = false, session: SessionStore) async -> Bool {
        await act(session) {
            try await session.apis.pairing.respond(to: request.id, accept: accept, keepMyColor: keepMyColor,
                                                   confirmOffer: accept && request.offer != nil)
        }
    }

    /// The partner gets the color I don't have, unless I swap.
    func addOnThisPhone(name: String, swapColors: Bool, session: SessionStore) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return await act(session) {
            try await session.apis.pairing.addOfflinePartner(name: trimmed)
            // The partner exists now; a failed swap must not read as "not added". Edit them to try again.
            if swapColors { try? await session.apis.pairing.swapColors() }
        }
    }

    func editPhonePartner(name: String, swapColors: Bool, session: SessionStore) async -> Bool {
        guard let partner = session.offlinePartner else { return false }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return await act(session) {
            if trimmed != partner.name { _ = try await session.apis.profiles.updateProfile(id: partner.id, name: trimmed) }
            if swapColors { try await session.apis.pairing.swapColors() }
        }
    }

    /// Unpair, or remove the partner on this phone. Shared history is hidden, read-only, under Past relationships.
    func endCouple(session: SessionStore) async -> Bool {
        await act(session) { try await session.apis.pairing.endCouple() }
    }

    func saveDates(datingSince: Date?, engagedOn: Date?, marriedOn: Date?, session: SessionStore) async -> Bool {
        guard let couple = session.couple else { return false }
        return await act(session) {
            try await session.apis.pairing.updateDates(coupleId: couple.id, datingSince: datingSince, engagedOn: engagedOn, marriedOn: marriedOn)
        }
    }

    private func act(_ session: SessionStore, recipient: (id: UUID, handle: String?)? = nil,
                     _ operation: () async throws -> Void) async -> Bool {
        guard !isWorking else { return false }
        isWorking = true
        clearMessage()
        defer { isWorking = false }
        do {
            try await operation()
            session.changes.invalidate(.plan, .reviews, .memories)
            await refresh(session: session)
            return true
        } catch {
            let text = PairingText.message(AppError(error), handle: recipient?.handle)
            message = text
            sendFailure = recipient.map { SendFailure(recipient: $0.id, message: text) }
            await refresh(session: session)         // the request may have changed under us
            return false
        }
    }
}
