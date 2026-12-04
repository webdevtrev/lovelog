import SwiftUI

struct CommunityDetailView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    let item: DiscoverItem
    let store: DiscoverStore
    @State private var idea: Idea?
    @State private var stats: CommunityStats?
    @State private var gone = false
    @State private var viewing: ViewerStart?

    private struct ViewerStart: Identifiable { let id: Int }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.s) {
                if let first = item.photos.first {
                    Button { viewing = ViewerStart(id: 0) } label: {
                        RemotePhoto(photo: first.asMemoryPhoto, tint: Palette.hairline.opacity(0.55)).frame(height: 240)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Photo 1 of \(item.photos.count). View full screen")
                }
                if gone {
                    EmptyState(title: "No longer available", message: "This date isn't in the community any more.", id: "community-gone")
                        .padding(Spacing.m)
                } else {
                    details.padding(Spacing.m)
                }
            }
        }
        .background(Palette.paper)
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if !gone { ToolbarItem(placement: .topBarTrailing) { ModerationButton(item: item) } } }
        .safeAreaInset(edge: .bottom) {
            if !gone {
                let added = store.added.contains(item.id)
                AppButton(title: added ? "Added to your plans" : "Add to my plans", fullWidth: true, id: "community-add") {
                    Task { await store.add(item.id, session: session) }
                }
                .disabled(added || store.isWorking)
                .padding(Spacing.m).background(Palette.paper)
            }
        }
        .fullScreenCover(item: $viewing) { PhotoViewer(photos: item.photos.map(\.asMemoryPhoto), index: $0.id) }
        .moderation(store) { dismiss() }
        .onAppear { store.clearMessage() }
        .task { await load() }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Spacing.s) {
            HStack(alignment: .firstTextBaseline) {
                Text(item.row.title).font(AppFont.display).foregroundStyle(Palette.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("community-title")
                Spacer(minLength: Spacing.xs)
                if let rating = stats?.avgRating { AverageRating(value: rating) }
            }
            Text(CommunityText.subtitle(place: item.row.placeName, meters: item.row.distanceM, sharer: nil))
                .font(AppFont.caption).foregroundStyle(Palette.inkSoft)
            if let sharer = item.sharer {
                HStack(spacing: Spacing.xs) {
                    InitialCircle(name: sharer.name, color: PersonColor.named(sharer.color, palette: session.palette), size: 26)
                    Text(sharedLine(sharer.name)).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                }
                .accessibilityElement(children: .combine)
            }
            if let text = idea?.description { Text(text).font(AppFont.body).foregroundStyle(Palette.ink) }
            if item.photos.count > 1 {
                FieldLabel(text: "Photos").padding(.top, Spacing.xs)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Spacing.xs), count: 3), spacing: Spacing.xs) {
                    ForEach(Array(item.photos.enumerated()), id: \.element.id) { index, photo in
                        Button { viewing = ViewerStart(id: index) } label: {
                            RemotePhoto(photo: photo.asMemoryPhoto, tint: Palette.hairline.opacity(0.55))
                                .aspectRatio(1, contentMode: .fit)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Photo \(index + 1). View full screen")
                    }
                }
            }
            if let message = store.message {
                Text(message).font(AppFont.caption).foregroundStyle(Palette.destructive).accessibilityIdentifier("community-error")
            }
        }
    }

    private func sharedLine(_ name: String) -> String {
        guard let done = stats?.completedCount, done > 0 else { return "Shared by \(name)" }
        return "Shared by \(name) · done \(CommunityText.times(done, one: "time", many: "times")) by others"
    }

    /// Offline, what the card already had stays. A date that's been hidden or taken down says so.
    private func load() async {
        try? await session.apis.community.recordView(ideaId: item.id)
        do {
            idea = try await session.apis.ideas.idea(id: item.id)
            stats = try await session.apis.community.stats(ideaId: item.id)
            gone = stats == nil || idea?.isPublished == false || idea?.hiddenAt != nil
        } catch {
            if case .unknown = AppError(error) { gone = true }
        }
    }
}
