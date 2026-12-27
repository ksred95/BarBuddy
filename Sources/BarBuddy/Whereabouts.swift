import CoreLocation
import Observation

/// Roughly where this Mac is, so nearby places can be listed first. It is only
/// looked up while searching for a place, and is never saved.
@MainActor @Observable
final class Whereabouts: NSObject, CLLocationManagerDelegate {
    static let shared = Whereabouts()

    private(set) var location: CLLocation?
    private(set) var status: CLAuthorizationStatus
    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var waiting: [CheckedContinuation<Void, Never>] = []
    /// Whether a search is waiting to know. Opening Settings alone must never look it up.
    @ObservationIgnored private var isWanted = false
    /// Tells the current search to run again once the location is known.
    @ObservationIgnored var onChange: () -> Void = {}

    override init() {
        status = manager.authorizationStatus
        super.init()
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.delegate = self
    }

    var isAllowed: Bool { status == .authorizedAlways || status == .authorized }

    /// Looks up the location unless a recent one is known.
    func refresh() {
        isWanted = true
        guard isAllowed, location.map({ $0.timestamp.timeIntervalSinceNow < -300 }) ?? true else { return }
        manager.requestLocation()
    }

    func requestAccess() async {
        guard status == .notDetermined else { return }
        await withCheckedContinuation { waiting.append($0); manager.requestWhenInUseAuthorization() }
    }

    #if DEBUG
    func pretend(_ place: CLLocation) { location = place }
    #endif

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        MainActor.assumeIsolated {
            status = manager.authorizationStatus
            if status != .notDetermined { waiting.forEach { $0.resume() }; waiting = [] }
            if !isAllowed, status != .notDetermined { location = nil }
            if isWanted { refresh() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated {
            guard let latest = locations.last else { return }
            location = latest; isWanted = false
            onChange()
        }
    }

    /// Without a location, places are still suggested, just not nearest first.
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
