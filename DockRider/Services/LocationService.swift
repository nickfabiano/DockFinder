import CoreLocation

/// What the rider has allowed, as far as directions and arrival are concerned.
enum LocationAccess: Equatable {
    case notDetermined
    /// Denied or restricted, or Location Services is off.
    case denied
    /// Allowed, but Precise Location is off, so fixes are kilometers wide and get ignored.
    case approximate
    case precise
}

/// Continuous, background-capable location for the ride.
/// Background updates need the "location" background mode (set in project.yml) and
/// "While Using" permission granted before the ride starts.
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var fixWaiters: [CheckedContinuation<CLLocation?, Never>] = []

    private(set) var lastLocation: CLLocation?
    var onUpdate: ((CLLocation) -> Void)?
    var onAuthorizationChange: ((CLAuthorizationStatus) -> Void)?

    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    var access: LocationAccess {
        switch manager.authorizationStatus {
        case .notDetermined:
            return .notDetermined
        case .denied, .restricted:
            return .denied
        case .authorizedAlways, .authorizedWhenInUse:
            return manager.accuracyAuthorization == .fullAccuracy ? .precise : .approximate
        @unknown default:
            return .notDetermined
        }
    }

    /// Key into NSLocationTemporaryUsageDescriptionDictionary (project.yml) for the reason shown.
    static let precisePurposeKey = "Ride"

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .otherNavigation
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.distanceFilter = 5
        manager.pausesLocationUpdatesAutomatically = false
    }

    func requestPermission() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    /// Asks to turn on Precise Location for this session when the rider has it off. Their answer
    /// comes back through `onAuthorizationChange`.
    func requestPrecise() {
        guard access == .approximate else { return }
        manager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: Self.precisePurposeKey) { _ in
            Task { @MainActor in
                self.onAuthorizationChange?(self.manager.authorizationStatus)
            }
        }
    }

    /// Foreground-only updates, used while planning a ride.
    func startPreview() {
        manager.startUpdatingLocation()
    }

    /// Ride mode: keeps running with the screen off or another app (like Music) in front.
    func startRide() {
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    func stop() {
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    /// Returns the next good fix, or the last known one after `timeout` seconds.
    func currentLocation(timeout: TimeInterval = 10) async -> CLLocation? {
        if let lastLocation, Date().timeIntervalSince(lastLocation.timestamp) < 30 {
            return lastLocation
        }
        // Without precise location no usable fix is coming, so don't make anyone wait for one.
        if access == .denied || access == .approximate {
            return lastLocation
        }
        manager.startUpdatingLocation()
        return await withCheckedContinuation { continuation in
            fixWaiters.append(continuation)
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.flushWaiters()
            }
        }
    }

    private func flushWaiters() {
        let waiters = fixWaiters
        fixWaiters.removeAll()
        waiters.forEach { $0.resume(returning: lastLocation) }
    }

    // MARK: CLLocationManagerDelegate

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            // Ignore stale or wildly inaccurate fixes.
            guard location.horizontalAccuracy >= 0, location.horizontalAccuracy < 100 else { return }
            self.lastLocation = location
            self.flushWaiters()
            self.onUpdate?(location)
        }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.onAuthorizationChange?(status)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient failures (no fix yet) are expected; the manager keeps trying.
        // Denied means no fix is coming, so stop anyone waiting for one.
        guard (error as? CLError)?.code == .denied else { return }
        Task { @MainActor in
            self.flushWaiters()
        }
    }
}
