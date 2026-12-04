import CoreLocation

/// One location fix, asked for only when someone chooses Nearest or the map.
@MainActor
final class LocationFinder: NSObject, CLLocationManagerDelegate {
    enum Outcome: Equatable { case found(GeoPoint), denied, unavailable }

    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<Outcome, Never>] = []

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func find() async -> Outcome {
        await withCheckedContinuation { continuation in
            waiting.append(continuation)
            guard waiting.count == 1 else { return }
            proceed()
        }
    }

    private func proceed() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: finish(.denied)
        default: manager.requestLocation()
        }
    }

    private func finish(_ outcome: Outcome) {
        let all = waiting
        waiting = []
        for continuation in all { continuation.resume(returning: outcome) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if !waiting.isEmpty && self.manager.authorizationStatus != .notDetermined { proceed() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return }
        Task { @MainActor in finish(.found(GeoPoint(latitude: place.latitude, longitude: place.longitude))) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in finish(.unavailable) }
    }
}
