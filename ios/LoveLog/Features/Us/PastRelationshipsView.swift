import Observation
import SwiftUI

/// A past couple: its lived dates stay readable by both people, and nothing in it can change.
struct ArchiveEntry: Identifiable, Hashable, Sendable {
    var couple: Couple
    var partner: Profile
    var id: UUID { couple.id }
}

@Observable @MainActor
final class PastRelationshipsStore {
    private(set) var state: Loadable<[ArchiveEntry]> = .idle

    /// Most recently ended first.
    func load(session: SessionStore) async {
        guard let me = session.profile?.id else { return }
        if state.value == nil { state = .loading }
        do {
            let ended = try await session.apis.pairing.myCouples()
                .filter { $0.isPast(for: me) }
                .sorted { ($0.endedAt ?? $0.createdAt) > ($1.endedAt ?? $1.createdAt) }
            let people = ended.isEmpty ? [] : try await session.apis.profiles.profiles(ids: ended.map { $0.partnerId(of: me) })
            session.remember(people)
            state = .loaded(ended.compactMap { couple in
                people.first { $0.id == couple.partnerId(of: me) }.map { ArchiveEntry(couple: couple, partner: $0) }
            })
        } catch {
            if state.value == nil { state = .failed(AppError(error)) }
        }
    }

    /// What the top of an archive says. Never promises anything about a partner whose account is gone.
    static func note(_ partner: Profile) -> String {
        if partner.deletedAt != nil { return "Read-only. \(partner.name)'s account has been deleted. These memories stay with you." }
        if partner.isPhoneOnly { return "Read-only. \(partner.name) was on this phone." }
        return "Read-only. \(partner.name) sees the same archive. Pair again and it all reopens."
    }

    static func span(_ couple: Couple) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).year()
        let from = (couple.respondedAt ?? couple.createdAt).formatted(style)
        return couple.endedAt.map { "\(from) – \($0.formatted(style))" } ?? from
    }
}

extension Couple {
    func isPast(for me: UUID) -> Bool { status == .ended && (inviterId == me || invitedId == me) }
}

/// Us → Past relationships. The only way into a past couple's dates, so nobody comes across them by accident.
/// A sheet, so it can't be left open behind another tab, and it closes when the app goes to the background.
struct PastRelationshipsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var store = PastRelationshipsStore()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SheetHeader(title: "Past relationships", cancelTitle: "Done", onCancel: { dismiss() }, id: "past")
                ScrollView {
                    VStack(spacing: Spacing.s) {
                        switch store.state {
                        case .idle, .loading: SkeletonList(rows: 1, id: "past-loading")
                        case .failed(let error): ErrorState(error: error, retry: { Task { await store.load(session: session) } }, id: "past-error")
                        case .loaded(let entries):
                            if entries.isEmpty { EmptyState(title: "Nothing here", message: "You have no past relationships.", id: "past-empty") }
                            ForEach(entries) { entry in
                                NavigationLink(value: entry) { PastRelationshipRow(entry: entry) }.buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(Spacing.m)
                }
            }
            .background(Palette.paper.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ArchiveEntry.self) { ArchiveView(entry: $0) }
        }
        .task { await store.load(session: session) }
        .onChange(of: scenePhase) { if scenePhase == .background { dismiss() } }
    }
}

struct PastRelationshipRow: View {
    let entry: ArchiveEntry

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 0) {
                Text(entry.partner.name).font(AppFont.label).foregroundStyle(Palette.ink)
                Text(PastRelationshipsStore.span(entry.couple)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.mutedMark).accessibilityHidden(true)
        }
        .padding(Spacing.m)
        .frame(minHeight: Hit.minimum)
        .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("archive-row")
    }
}

struct ArchiveView: View {
    @Environment(SessionStore.self) private var session
    let entry: ArchiveEntry
    @State private var memories: Loadable<[Memory]> = .idle

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Spacing.s) {
                Text("Archive").font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                Label(PastRelationshipsStore.note(entry.partner), systemImage: "lock")
                    .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    .padding(Spacing.m).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                    .accessibilityIdentifier("archive-note")
                switch memories {
                case .idle, .loading: SkeletonList(id: "archive-loading")
                case .failed(let error): ErrorState(error: error, retry: { Task { await load() } }, id: "archive-error")
                case .loaded(let list):
                    if list.isEmpty {
                        EmptyState(title: "No lived dates", message: "Nothing was marked done while you were paired.", id: "archive-empty")
                    }
                    ForEach(MemoryMonth.group(list)) { month in
                        Text(month.id.formatted(.dateTime.month(.wide).year()).uppercased())
                            .font(AppFont.data).foregroundStyle(Palette.inkSoft)
                        ForEach(month.memories) { memory in
                            NavigationLink { MemoryDetailView(memory: memory) } label: { MemoryCard(memory: memory) }.buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(Spacing.m)
        }
        .background(Palette.paper)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        if memories.value == nil { memories = .loading }
        do {
            let dates = try await session.apis.ideas.lived(couple: entry.couple.id)
            memories = .loaded(try await Memory.load(dates, api: session.apis.reviews))
        }
        catch { memories = .failed(AppError(error)) }
    }
}
