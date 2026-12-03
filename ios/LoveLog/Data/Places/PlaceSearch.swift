import Foundation
import MapKit
import Observation

/// A place attached to an idea. Typed-in places have a name only.
struct PickedPlace: Equatable, Sendable {
    var name: String
    var address: String?
    var location: GeoPoint?

    /// nil when the text is blank.
    static func typed(_ text: String) -> PickedPlace? {
        let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : PickedPlace(name: name)
    }
}

/// Suggestions from `MKLocalSearchCompleter` (debounced), resolved with `MKLocalSearch` when one is picked.
@Observable @MainActor
final class PlaceSearch: NSObject {
    static let debounce = Duration.milliseconds(300)

    var query = "" { didSet { if query != oldValue { schedule() } } }
    private(set) var suggestions: [MKLocalSearchCompletion] = []
    private(set) var failed = false
    private(set) var isResolving = false

    @ObservationIgnored private let completer = MKLocalSearchCompleter()
    @ObservationIgnored private var pending: Task<Void, Never>?

    override init() {
        super.init()
        completer.resultTypes = [.pointOfInterest, .address]
        completer.delegate = self
    }

    private func schedule() {
        pending?.cancel()
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 2 else { completer.cancel(); suggestions = []; failed = false; return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: Self.debounce)
            guard !Task.isCancelled else { return }
            self?.completer.queryFragment = text
        }
    }

    /// Name, address and coordinates for a suggestion; nil if Maps couldn't be reached.
    func resolve(_ suggestion: MKLocalSearchCompletion) async -> PickedPlace? {
        isResolving = true
        defer { isResolving = false }
        do {
            let response = try await MKLocalSearch(request: MKLocalSearch.Request(completion: suggestion)).start()
            guard let item = response.mapItems.first else { failed = true; return nil }
            let coordinate = item.location.coordinate
            let address = item.address?.fullAddress ?? (suggestion.subtitle.isEmpty ? nil : suggestion.subtitle)
            return PickedPlace(name: item.name ?? suggestion.title, address: address,
                               location: GeoPoint(latitude: coordinate.latitude, longitude: coordinate.longitude))
        } catch {
            failed = true
            return nil
        }
    }
}

extension PlaceSearch: MKLocalSearchCompleterDelegate {
    // MapKit calls these on the main thread.
    nonisolated func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        MainActor.assumeIsolated {
            suggestions = Array(self.completer.results.prefix(8))
            failed = false
        }
    }

    nonisolated func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: any Error) {
        MainActor.assumeIsolated {
            suggestions = []
            failed = true
        }
    }
}
