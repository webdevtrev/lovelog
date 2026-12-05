import SwiftUI

/// Everything Discover pushes. One path for all of it, so what was pushed last is what's on top.
enum DiscoverRoute: Hashable {
    case map
    case item(DiscoverItem)
}

struct DiscoverView: View {
    @Environment(SessionStore.self) private var session
    @State private var store = DiscoverStore()
    @State private var finder = LocationFinder()
    @State private var locationNote: String?
    @State private var path: [DiscoverRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Spacing.s) {
                    Text("Discover").font(AppFont.display).foregroundStyle(Palette.ink).accessibilityAddTraits(.isHeader)
                    Text("Ideas other couples have shared.").font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                    controls
                    if let locationNote {
                        Text(locationNote).font(AppFont.caption).foregroundStyle(Palette.inkSoft)
                            .accessibilityIdentifier("discover-location-note")
                    }
                    content
                }
                .padding(Spacing.m)
            }
            .background(Palette.paper)
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await store.refresh(session: session, force: true) }
            .navigationDestination(for: DiscoverRoute.self) { route in
                switch route {
                case .map: DiscoverMapView(store: store, finder: finder)
                case .item(let item): CommunityDetailView(item: item, store: store)
                }
            }
        }
        .task(id: session.changes.version(.community)) { await store.refresh(session: session) }
        .moderation(store)
        .accessibilityIdentifier("tab-discover")
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.xs) {
                Menu {
                    ForEach(DiscoverSort.allCases, id: \.self) { option in
                        Button(option.label) { Task { await pick(option) } }.accessibilityIdentifier("discover-sort-\(option.rawValue)")
                    }
                } label: { pill("Sort: \(store.sort.label)", systemImage: "line.3.horizontal.decrease") }
                .accessibilityIdentifier("discover-sort")
                Button { path.append(.map) } label: { pill("Map", systemImage: "mappin") }
                    .accessibilityIdentifier("discover-map")
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.xs) {
                    chip("All", key: nil)
                    ForEach(store.categories) { chip($0.label, key: $0.key) }
                }
            }
        }
    }

    private func pill(_ text: String, systemImage: String) -> some View {
        Label(text, systemImage: systemImage).font(AppFont.label).foregroundStyle(Palette.ink)
            .padding(.horizontal, Spacing.m).frame(minHeight: Hit.minimum)
            .background(Palette.card, in: Capsule()).overlay(Capsule().strokeBorder(Palette.hairline))
    }

    private func chip(_ label: String, key: String?) -> some View {
        let on = store.category == key
        return Button { Task { await store.choose(category: key, session: session) } } label: {
            Text(label).font(AppFont.label).foregroundStyle(on ? .white : Palette.ink)
                .padding(.horizontal, Spacing.m).frame(minHeight: Hit.minimum)
                .background(on ? session.personColor.color : Palette.card, in: Capsule())
                .overlay(Capsule().strokeBorder(on ? Color.clear : Palette.hairline))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("discover-category-\(key ?? "all")")
    }

    private func pick(_ sort: DiscoverSort) async {
        locationNote = nil
        guard sort == .nearest else { await store.choose(sort: sort, here: nil, session: session); return }
        switch await finder.find() {
        case .found(let point): await store.choose(sort: .nearest, here: point, session: session)
        case .denied: locationNote = "Location is off for Love Log. Turn it on in Settings to sort by distance."
        case .unavailable: locationNote = "Couldn't find your location just now."
        }
    }

    @ViewBuilder private var content: some View {
        switch store.state {
        case .idle, .loading: SkeletonList(id: "discover-loading")
        case .failed(let error): ErrorState(error: error, retry: { Task { await store.refresh(session: session, force: true) } }, id: "discover-error")
        case .loaded(let items):
            if items.isEmpty {
                EmptyState(title: "Nothing here yet",
                           message: store.category == nil ? "When other couples share a date, it'll show up here."
                                                          : "No one has shared a date in this category yet.",
                           id: "discover-empty")
            }
            ForEach(items) { item in
                DiscoverCard(item: item, store: store)
                    .onAppear { if item.id == items.last?.id { Task { await store.loadMore(session: session) } } }
            }
            if store.isLoadingMore { SkeletonList(rows: 1, id: "discover-more-loading") }
            if store.moreFailed {
                AppButton(title: "Load more", kind: .secondary, fullWidth: true, id: "discover-load-more") {
                    Task { await store.loadMore(session: session) }
                }
            }
        }
    }
}

struct DiscoverCard: View {
    @Environment(SessionStore.self) private var session
    let item: DiscoverItem
    let store: DiscoverStore

    var body: some View {
        NavigationLink(value: DiscoverRoute.item(item)) {
            VStack(alignment: .leading, spacing: 0) {
                if let photo = item.photos.first {
                    RemotePhoto(photo: photo.asMemoryPhoto, tint: Palette.hairline.opacity(0.55)).frame(height: 130)
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(item.row.title).font(AppFont.cardTitle).foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: Spacing.xs)
                        if let rating = item.row.avgRating { AverageRating(value: rating) }
                    }
                    .padding(.trailing, item.photos.isEmpty ? Hit.minimum : 0)
                    Text(CommunityText.subtitle(place: item.row.placeName, meters: item.row.distanceM, sharer: item.sharerName))
                        .font(AppFont.caption).foregroundStyle(Palette.inkSoft).multilineTextAlignment(.leading)
                    if let category = item.row.category { Badge(text: category, style: .category(category)) }
                }
                .padding(Spacing.m)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Palette.card)
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(Palette.hairline))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("discover-card-\(item.id.uuidString.lowercased())")
        .overlay(alignment: .topTrailing) { ModerationButton(item: item).padding(Spacing.xxs) }
    }
}

struct AverageRating: View {
    let value: Double
    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: "star.fill").foregroundStyle(Palette.gold)
            Text(value.formatted(.number.precision(.fractionLength(1)))).foregroundStyle(Palette.ink)
        }
        .font(AppFont.label)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Average rating \(value.formatted(.number.precision(.fractionLength(1)))) out of 5")
    }
}
