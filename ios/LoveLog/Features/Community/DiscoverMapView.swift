import MapKit
import SwiftUI

struct DiscoverMapView: View {
    @Environment(SessionStore.self) private var session
    let store: DiscoverStore
    let finder: LocationFinder
    @State private var camera = MapCameraPosition.automatic
    @State private var region: MKCoordinateRegion?
    @State private var selected: UUID?
    /// Coming back from a date runs `.task` again; the map should be where it was left.
    @State private var opened = false

    var body: some View {
        Map(position: $camera, selection: $selected) {
            UserAnnotation()
            ForEach(store.mapItems) { item in
                if let point = item.row.location {
                    Marker(item.row.avgRating.map { "\(item.row.title) · \($0.formatted(.number.precision(.fractionLength(1)))) ★" } ?? item.row.title,
                           coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude))
                        .tint(PersonColor.named(item.sharer?.color ?? "", palette: session.palette).color)
                        .tag(item.id)
                }
            }
        }
        .onMapCameraChange { region = $0.region }
        .safeAreaInset(edge: .top) {
            AppButton(title: "Search this area", kind: .secondary, id: "map-search-area") { Task { await searchArea() } }
                .padding(.top, Spacing.xs)
        }
        .safeAreaInset(edge: .bottom) { cards }
        .toolbar(.hidden, for: .tabBar)
        .navigationTitle("Map")
        .navigationBarTitleDisplayMode(.inline)
        .task { await open() }
    }

    @ViewBuilder private var cards: some View {
        if store.isLoadingMap && store.mapItems.isEmpty {
            note("Looking for dates…")
        } else if store.mapFailed {
            note("Couldn't load dates. Move the map or search again.")
        } else if store.mapItems.isEmpty {
            note("No shared dates in this area yet.")
        } else {
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.s) { ForEach(store.mapItems) { card($0).id($0.id) } }
                        .padding(.horizontal, Spacing.m)
                }
                .onChange(of: selected) { if let selected { withAnimation { reader.scrollTo(selected, anchor: .center) } } }
            }
            .padding(.bottom, Spacing.s)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(AppFont.caption).foregroundStyle(Palette.ink).padding(Spacing.m)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .padding(.bottom, Spacing.s).accessibilityIdentifier("map-note")
    }

    private func card(_ item: DiscoverItem) -> some View {
        NavigationLink(value: DiscoverRoute.item(item)) {
            VStack(alignment: .leading, spacing: Spacing.xxs) {
                Text(item.row.title).font(AppFont.cardTitle).foregroundStyle(Palette.ink).lineLimit(1)
                Text(CommunityText.subtitle(place: item.row.placeName, meters: item.row.distanceM, sharer: item.sharerName))
                    .font(AppFont.caption).foregroundStyle(Palette.inkSoft).lineLimit(2).multilineTextAlignment(.leading)
                if let rating = item.row.avgRating { AverageRating(value: rating) }
            }
            .padding(Spacing.m).padding(.trailing, Hit.minimum)
            .frame(width: 260, alignment: .leading)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                .strokeBorder(selected == item.id ? session.personColor.color : Palette.hairline, lineWidth: selected == item.id ? 1.5 : 1))
            .accessibilityElement(children: .combine)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("map-card-\(item.id.uuidString.lowercased())")
        .overlay(alignment: .topTrailing) { ModerationButton(item: item) }
    }

    /// Shows what's been shared without waiting for a location, then adds distances if I allow one.
    private func open() async {
        guard !opened else { return }
        await store.loadMap(near: nil, radiusMeters: nil, session: session)
        guard !Task.isCancelled else { return }
        camera = .automatic
        opened = !store.mapFailed
        if case .found(let here) = await finder.find() {
            await store.loadMap(near: here, radiusMeters: nil, session: session)
        }
    }

    private func searchArea() async {
        guard let region else { return }
        let center = GeoPoint(latitude: region.center.latitude, longitude: region.center.longitude)
        await store.loadMap(near: center, radiusMeters: Self.radius(of: region), session: session)
    }

    /// Reaches the corners of what's visible.
    static func radius(of region: MKCoordinateRegion) -> Double {
        let metersPerDegree = 111_320.0
        let north = region.span.latitudeDelta / 2 * metersPerDegree
        let east = region.span.longitudeDelta / 2 * metersPerDegree * cos(region.center.latitude * .pi / 180)
        return (north * north + east * east).squareRoot()
    }
}
