import SwiftUI

struct MemoriesView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = MemoriesStore()
    @State private var archive = ArchiveStore()

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Memories").font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    content
                    ForEach(archive.entries) { entry in
                        NavigationLink(value: entry) { ArchiveRow(entry: entry) }.buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Spacing.m)
            }
            .background(Palette.paper)
            .refreshable { await store.refresh(session: session, force: true); await archive.load(session: session) }
            .navigationDestination(for: ArchiveEntry.self) { ArchiveView(entry: $0) }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: UUID.self) { id in
                if let memory = store.state.value?.first(where: { $0.id == id }) { MemoryDetailView(memory: memory) }
            }
        }
        .accessibilityIdentifier("tab-memories")
        .task(id: TaskKey(version: session.changes.version(.memories), couple: session.couple?.id)) {
            await store.refresh(session: session)
            await archive.load(session: session)
        }
    }

    private struct TaskKey: Equatable { let version: Int; let couple: UUID? }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .idle, .loading:
            SkeletonList(id: "memories-loading")
        case .failed(let error):
            ErrorState(error: error, retry: { Task { await store.refresh(session: session, force: true) } }, id: "memories-error")
        case .loaded(let memories):
            if memories.isEmpty {
                EmptyState(title: "No memories yet", message: "Dates you've lived and reviewed will collect here.", id: "memories-empty")
            } else {
                Text(MemoryText.count(store.total)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                ForEach(MemoryMonth.group(memories)) { month in
                    Text(month.id.formatted(.dateTime.month(.wide).year()).uppercased())
                        .font(AppFont.data).foregroundStyle(Palette.inkSoft)
                        .padding(.top, Spacing.xs).accessibilityAddTraits(.isHeader)
                    ForEach(month.memories) { memory in
                        NavigationLink(value: memory.id) { MemoryCard(memory: memory) }.buttonStyle(.plain)
                    }
                }
                if store.hasMore {
                    if store.moreFailed {
                        AppButton(title: "Load more", kind: .secondary, fullWidth: true, id: "memories-more") {
                            Task { await store.loadMore(session: session) }
                        }
                    } else {
                        SkeletonList(rows: 1, id: "memories-loading-more")
                            .task(id: memories.count) { await store.loadMore(session: session) }
                    }
                }
            }
        }
    }
}

struct MemoryCard: View {
    @Environment(SessionStore.self) private var session
    let memory: Memory

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !memory.photos.isEmpty { header }
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(memory.idea.title).font(AppFont.cardTitle).foregroundStyle(Palette.ink)
                Text(MemoryText.line(memory.idea)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                HStack(spacing: Spacing.m) {
                    ForEach(memory.reviews) { review in
                        HStack(spacing: Spacing.xxs) {
                            if memory.idea.coupleId != nil { PersonDot(id: review.authorId) }
                            StarRating(rating: review.rating, displaySize: 12, id: "memory-stars-\(review.id.uuidString.lowercased())")
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityLabel("\(MemoryText.who(review.authorId, session: session)): \(review.rating) out of 5 stars")
                    }
                }
            }
            .padding(Spacing.m)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Palette.card)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("memory-card-\(memory.id.uuidString.lowercased())")
    }

    private var header: some View {
        GeometryReader { proxy in
            let shown = Array(memory.photos.prefix(2))
            HStack(spacing: 2) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, photo in
                    RemotePhoto(photo: photo, tint: MemoryText.color(photo.authorId, session: session).tint)
                        .frame(width: shown.count == 1 ? proxy.size.width : (proxy.size.width - 2) * (index == 0 ? 2.0 / 3 : 1.0 / 3))
                }
            }
        }
        .frame(height: 120)
        .accessibilityHidden(true)
    }
}

/// A person's initial in their color.
struct PersonDot: View {
    @Environment(SessionStore.self) private var session
    let id: UUID
    @ScaledMetric(relativeTo: .caption) private var size: CGFloat = 18

    var body: some View {
        Circle().fill(MemoryText.color(id, session: session).color)
            .frame(width: size, height: size)
            .overlay { Text(String(session.person(id)?.name.prefix(1) ?? "?")).font(.custom("Inter", size: 10, relativeTo: .caption).weight(.semibold)).foregroundStyle(.white) }
            .accessibilityHidden(true)
    }
}

enum MemoryText {
    static func count(_ total: Int) -> String { total == 1 ? "1 date, and counting." : "\(total) dates, and counting." }
    static func line(_ idea: Idea) -> String {
        [idea.completedAt.map(IdeaText.shortDate), idea.placeName].compactMap { $0 }.joined(separator: " · ")
    }
    @MainActor static func who(_ id: UUID, session: SessionStore) -> String {
        id == session.profile?.id ? "You" : session.person(id)?.name ?? "Partner"
    }
    @MainActor static func color(_ id: UUID, session: SessionStore) -> PersonColor {
        PersonColor.named(session.person(id)?.color ?? "", palette: session.palette)
    }
}
