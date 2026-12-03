import Observation
import SwiftUI

/// A past couple: its lived dates stay readable by both people, and nothing in it can change.
struct ArchiveEntry: Identifiable, Hashable, Sendable {
    var couple: Couple
    var partner: Profile
    var dates: [Idea]
    var id: UUID { couple.id }
}

@Observable @MainActor
final class ArchiveStore {
    private(set) var entries: [ArchiveEntry] = []

    /// A failure keeps the last answer; the timeline above has its own error state.
    func load(session: SessionStore) async {
        guard let me = session.profile?.id, let couples = try? await session.apis.pairing.myCouples() else { return }
        let ended = couples.filter { $0.status == .ended && ($0.inviterId == me || $0.invitedId == me) }
        guard !ended.isEmpty else { entries = []; return }
        guard let people = try? await session.apis.profiles.profiles(ids: ended.map { $0.partnerId(of: me) }) else { return }
        session.remember(people)
        var next: [ArchiveEntry] = []
        for couple in ended {
            guard let partner = people.first(where: { $0.id == couple.partnerId(of: me) }),
                  let dates = try? await session.apis.ideas.lived(couple: couple.id) else { continue }
            next.append(ArchiveEntry(couple: couple, partner: partner, dates: dates))
        }
        entries = next
    }

    static func span(_ couple: Couple) -> String {
        let style = Date.FormatStyle.dateTime.month(.abbreviated).year()
        let from = (couple.respondedAt ?? couple.createdAt).formatted(style)
        return couple.endedAt.map { "\(from) – \($0.formatted(style))" } ?? from
    }
}

struct ArchiveRow: View {
    let entry: ArchiveEntry

    var body: some View {
        HStack {
            Image(systemName: "archivebox").foregroundStyle(Palette.inkSoft).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("Archive · with \(entry.partner.name)").font(AppFont.label).foregroundStyle(Palette.ink)
                Text("\(ArchiveStore.span(entry.couple)) · \(entry.dates.count == 1 ? "1 date" : "\(entry.dates.count) dates")")
                    .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Palette.mutedMark)
        }
        .padding(Spacing.m)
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
                Label("Read-only. \(entry.partner.name) \(entry.partner.isPhoneOnly ? "was on this phone." : "sees the same archive. Pair again and it all reopens.")",
                      systemImage: "lock")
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
        do { memories = .loaded(try await Memory.load(entry.dates, api: session.apis.reviews)) }
        catch { memories = .failed(AppError(error)) }
    }
}
