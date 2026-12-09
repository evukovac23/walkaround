import CoreLocation
import Observation

/// Wraps CLLocationManager for walk tracking.
///
/// Only "When In Use" permission is requested. A walk started in the
/// foreground keeps receiving updates in the background thanks to
/// `allowsBackgroundLocationUpdates` and the blue status bar indicator.
/// Locations are handed to `onLocations` and are never sent anywhere.
@Observable
final class LocationTracker: NSObject, CLLocationManagerDelegate {
    /// Fixes worse than this (in meters) are ignored. Each travel mode has
    /// its own, stricter limit for marking streets (see `TravelMode`).
    static let maxHorizontalAccuracy: CLLocationAccuracy = 40
    /// Fixes older than this (in seconds) are ignored.
    static let maxLocationAge: TimeInterval = 10

    private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    private(set) var isTracking = false
    private(set) var lastLocation: CLLocation?

    /// Called on the main thread with every batch of accepted fixes while tracking.
    @ObservationIgnored var onLocations: (([CLLocation]) -> Void)?
    /// Called on the main thread when tracking starts or stops.
    @ObservationIgnored var onTrackingChange: (() -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var wantsToStart = false
    /// Keeps "While Using" access for a walk started from a widget or
    /// control while the app is in the background.
    @ObservationIgnored private var backgroundSession: CLBackgroundActivitySession?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5
        manager.activityType = .fitness
        manager.pausesLocationUpdatesAutomatically = false
        authorizationStatus = manager.authorizationStatus
    }

    var isAuthorized: Bool {
        authorizationStatus == .authorizedWhenInUse || authorizationStatus == .authorizedAlways
    }

    var isDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    func requestPermission() {
        if authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func startTracking() {
        guard !isTracking else { return }
        guard isAuthorized else {
            wantsToStart = true
            requestPermission()
            return
        }
        wantsToStart = false
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        backgroundSession = CLBackgroundActivitySession()
        manager.startUpdatingLocation()
        isTracking = true
        onTrackingChange?()
    }

    func stopTracking() {
        wantsToStart = false
        guard isTracking else { return }
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        backgroundSession?.invalidate()
        backgroundSession = nil
        isTracking = false
        onTrackingChange?()
    }

    // MARK: - CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        if isAuthorized, wantsToStart {
            startTracking()
        } else if !isAuthorized {
            stopTracking()
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let accepted = locations.filter { location in
            location.horizontalAccuracy >= 0
                && location.horizontalAccuracy <= Self.maxHorizontalAccuracy
                && abs(location.timestamp.timeIntervalSinceNow) <= Self.maxLocationAge
        }
        guard let newest = accepted.last else { return }
        lastLocation = newest
        onLocations?(accepted)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if let clError = error as? CLError, clError.code == .denied {
            stopTracking()
        }
    }
}
