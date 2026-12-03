import Observation
import SwiftUI

/// "Share any past ideas?" Nothing is ticked, nothing is shared unless picked.
@Observable @MainActor
final class ShareIdeasStore {
    private(set) var ideas: Loadable<[Idea]> = .idle
    var picked: Set<UUID> = []
    private(set) var isSharing = false
    private(set) var message: String?

    func load(session: SessionStore) async {
        guard let me = session.profile?.id else { return }
        if ideas.value == nil { ideas = .loading }
        do { ideas = .loaded(try await session.apis.ideas.solo(me: me)) } catch { ideas = .failed(AppError(error)) }
    }

    /// One idea at a time, as the database requires. Returns true when everything picked was shared.
    func share(session: SessionStore) async -> Bool {
        guard !isSharing else { return false }
        isSharing = true
        message = nil
        defer { isSharing = false }
        var succeeded = true
        for idea in (ideas.value ?? []) where picked.contains(idea.id) {
            do {
                try await session.apis.ideas.shareWithPartner(id: idea.id)
                picked.remove(idea.id)
            } catch {
                message = PairingText.message(AppError(error))
                succeeded = false
                break
            }
        }
        session.changes.invalidate(.plan, .reviews, .memories)
        await load(session: session)
        return succeeded
    }
}

/// Remembers which couples have already been shown the share step, so it's offered once and never again.
enum ShareOffer {
    private static func key(_ couple: UUID) -> String { "shareOffered.\(couple.uuidString)" }
    static func wasMade(_ couple: UUID, defaults: UserDefaults = .standard) -> Bool { defaults.bool(forKey: key(couple)) }
    static func record(_ couple: UUID, defaults: UserDefaults = .standard) { defaults.set(true, forKey: key(couple)) }
}

struct ShareIdeasView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = ShareIdeasStore()
    let onDone: () -> Void

    private var partnerName: String { session.partner?.name ?? "your partner" }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Share any past ideas with \(partnerName)?").font(AppFont.section).foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier("share-title")
                    Text("Nothing is shared unless you pick it. You can share more later from the Us tab.")
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    content
                    if let message = store.message { Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
            }
            VStack(spacing: Spacing.xs) {
                if !store.picked.isEmpty {
                    AppButton(title: store.picked.count == 1 ? "Share 1 idea" : "Share \(store.picked.count) ideas",
                              fullWidth: true, id: "share-confirm") {
                        Task { if await store.share(session: session) { onDone() } }
                    }
                    .disabled(store.isSharing)
                }
                AppButton(title: "Not now", kind: .text, fullWidth: true, id: "share-skip", action: onDone)
            }
            .padding(Spacing.m)
        }
        .background(Palette.paper.ignoresSafeArea())
        .onAppear { if let couple = session.couple?.id { ShareOffer.record(couple) } }
        .task { await store.load(session: session) }
    }

    @ViewBuilder private var content: some View {
        switch store.ideas {
        case .idle, .loading: SkeletonList(id: "share-loading")
        case .failed(let error): ErrorState(error: error, retry: { Task { await store.load(session: session) } }, id: "share-error")
        case .loaded(let ideas):
            if ideas.isEmpty {
                EmptyState(title: "Nothing to share", message: "Everything you've saved is already shared.", id: "share-empty")
            } else {
                ForEach(ideas) { row($0) }
            }
        }
    }

    private func row(_ idea: Idea) -> some View {
        let on = store.picked.contains(idea.id)
        let detail = idea.status == .completed
            ? "Memory · \(idea.completedAt.map(IdeaText.shortDate) ?? "lived") · your review stays yours"
            : "Idea · \(idea.scheduledAt.map(IdeaText.dayDate) ?? "no date set")"
        return Button { if on { store.picked.remove(idea.id) } else { store.picked.insert(idea.id) } } label: {
            HStack(spacing: Spacing.s) {
                Image(systemName: on ? "checkmark.square.fill" : "square")
                    .foregroundStyle(on ? session.personColor.color : Palette.mutedMark)
                VStack(alignment: .leading, spacing: 0) {
                    Text(idea.title).font(AppFont.label).foregroundStyle(Palette.ink)
                    Text(detail).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                }
                Spacer(minLength: 0)
            }
            .padding(Spacing.s).frame(minHeight: Hit.minimum)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("share-row-\(idea.id.uuidString.lowercased())")
    }
}
