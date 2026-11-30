import Combine
import CoreLocation

/// GPS speed for the speed gate and the speed readouts.
final class LocationService: NSObject, ObservableObject {
    /// Current speed in m/s, or nil when unknown (no fix, invalid reading, or stale).
    @Published private(set) var speedMetersPerSecond: Double?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined

    /// Readings older than this are treated as unknown.
    private let staleAfter: TimeInterval = 5
    private let manager = CLLocationManager()
    private var lastFixAt: Date?
    private var stalenessTimer: Timer?

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .automotiveNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = manager.authorizationStatus
    }

    func start() {
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
        manager.startUpdatingLocation()
        if stalenessTimer == nil {
            stalenessTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                self?.expireStaleSpeed()
            }
        }
    }

    /// Keeps speed updates flowing while the app is backgrounded during monitoring.
    /// Requires the `location` UIBackgroundModes entry in Info.plist.
    func setBackgroundUpdates(_ enabled: Bool) {
        manager.allowsBackgroundLocationUpdates = enabled
        manager.showsBackgroundLocationIndicator = enabled
    }

    private func expireStaleSpeed() {
        if let lastFixAt, Date().timeIntervalSince(lastFixAt) > staleAfter {
            speedMetersPerSecond = nil
        }
    }
}

extension LocationService: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if isAuthorized {
            manager.startUpdatingLocation()
        } else {
            speedMetersPerSecond = nil
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        lastFixAt = location.timestamp
        speedMetersPerSecond = location.speed >= 0 ? location.speed : nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Transient errors (e.g. no fix yet) are expected; staleness handling clears the speed.
    }
}
