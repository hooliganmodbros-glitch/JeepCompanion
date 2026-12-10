import Foundation
import CoreLocation

/// Direction of travel from GPS. Unaffected by MagSafe magnets, unlike the phone's compass.
/// GPS only knows your direction while you're moving, so when you stop it keeps the last one.
@MainActor
final class GPSHeading: NSObject, ObservableObject {
    /// Degrees from true north (0 = N, 90 = E). Nil until the first reading while moving.
    @Published private(set) var heading: Double?
    /// True while the heading is live (moving); false when it's the last known direction.
    @Published private(set) var isLive = false
    @Published private(set) var authorized = false

    private let manager = CLLocationManager()
    private var lastFix = Date.distantPast

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
        manager.activityType = .otherNavigation
        manager.distanceFilter = kCLDistanceFilterNone
        heading = UserDefaults.standard.object(forKey: "lastGPSHeading") as? Double
    }

    func start() {
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.startUpdatingLocation()
        default: break
        }
    }

    func stop() { manager.stopUpdatingLocation() }

    private func handle(course: Double, courseAccuracy: Double, speed: Double) {
        // Course is only meaningful above walking pace and with a decent accuracy estimate.
        guard speed > 1.5, course >= 0, courseAccuracy >= 0, courseAccuracy < 25 else {
            if Date().timeIntervalSince(lastFix) > 4 { isLive = false }
            return
        }
        lastFix = Date()
        isLive = true
        heading = course
        UserDefaults.standard.set(course, forKey: "lastGPSHeading")
    }
}

extension GPSHeading: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorized = status == .authorizedWhenInUse || status == .authorizedAlways
            if authorized { manager.startUpdatingLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let course = loc.course, accuracy = loc.courseAccuracy, speed = loc.speed
        MainActor.assumeIsolated { handle(course: course, courseAccuracy: accuracy, speed: speed) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
