import CoreLocation
import MapKit

enum NavigationEvent: Equatable {
    /// Something to say, e.g. "In 400 feet, turn left onto 6th Ave".
    case instruction(String)
    /// The rider has left the route; recalculate.
    case offRoute
}

/// Cycling directions to the target dock, with simple turn-by-turn progress tracking.
@MainActor
final class RouteNavigator {
    private(set) var route: MKRoute?
    private var nextStepIndex = 1
    private var announcedApproach: Set<Int> = []
    private var offRouteStrikes = 0
    private var lastOffRouteAt: Date?

    static let approachAnnounceMeters: CLLocationDistance = 150
    static let maneuverAnnounceMeters: CLLocationDistance = 35
    static let offRouteMeters: CLLocationDistance = 50

    /// Bike directions when Apple Maps has them, otherwise walking directions as a fallback.
    func calculate(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) async throws -> MKRoute {
        #if compiler(>=6.2) // `.cycling` is only in the iOS 26 SDK (Xcode 26) and later
        do {
            return try await directions(from: origin, to: destination, transport: .cycling)
        } catch {
            // No bike route here; fall back to walking directions below.
        }
        #endif
        return try await directions(from: origin, to: destination, transport: .walking)
    }

    func start(_ route: MKRoute) {
        self.route = route
        nextStepIndex = 1 // step 0 is "start on route" and has no maneuver
        announcedApproach = []
        offRouteStrikes = 0
    }

    func clear() {
        route = nil
    }

    /// The next maneuver to announce up front when a route starts, if any.
    var firstInstruction: String? {
        guard let route, route.steps.count > 1 else { return nil }
        let step = route.steps[1]
        guard !step.instructions.isEmpty else { return nil }
        return "In \(SpokenText.distance(route.steps[0].distance)), \(lowercasedFirst(step.instructions))"
    }

    func update(location: CLLocation) -> NavigationEvent? {
        guard let route else { return nil }

        if location.horizontalAccuracy <= 30 {
            if distance(from: location.coordinate, to: route.polyline) > Self.offRouteMeters {
                offRouteStrikes += 1
            } else {
                offRouteStrikes = 0
            }
            if offRouteStrikes >= 3, lastOffRouteAt.map({ Date().timeIntervalSince($0) > 20 }) ?? true {
                offRouteStrikes = 0
                lastOffRouteAt = Date()
                return .offRoute
            }
        }

        let steps = route.steps
        // Skip past any maneuvers the rider has already passed.
        while nextStepIndex + 1 < steps.count,
              location.distance(from: maneuverPoint(steps[nextStepIndex + 1])) < location.distance(from: maneuverPoint(steps[nextStepIndex])),
              location.distance(from: maneuverPoint(steps[nextStepIndex + 1])) < Self.approachAnnounceMeters {
            nextStepIndex += 1
        }
        guard nextStepIndex < steps.count else { return nil }

        let step = steps[nextStepIndex]
        guard !step.instructions.isEmpty else {
            nextStepIndex += 1
            return nil
        }
        let distanceToManeuver = location.distance(from: maneuverPoint(step))

        if distanceToManeuver <= Self.maneuverAnnounceMeters {
            nextStepIndex += 1
            return .instruction(step.instructions)
        }
        if distanceToManeuver <= Self.approachAnnounceMeters, !announcedApproach.contains(nextStepIndex) {
            announcedApproach.insert(nextStepIndex)
            // Skip the heads-up when the previous maneuver was moments ago; the "now" call is enough.
            if steps[nextStepIndex - 1].distance > Self.approachAnnounceMeters * 1.5 {
                return .instruction("In \(SpokenText.distance(distanceToManeuver)), \(lowercasedFirst(step.instructions))")
            }
        }
        return nil
    }

    // MARK: Helpers

    private func directions(from origin: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D,
                            transport: MKDirectionsTransportType) async throws -> MKRoute {
        let request = MKDirections.Request()
        request.source = MKMapItem(placemark: MKPlacemark(coordinate: origin))
        request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
        request.transportType = transport
        let response = try await MKDirections(request: request).calculate()
        guard let route = response.routes.first else { throw MKError(.directionsNotFound) }
        return route
    }

    /// Where the step's maneuver happens: the first point of its polyline.
    private func maneuverPoint(_ step: MKRoute.Step) -> CLLocation {
        let coordinate = step.polyline.pointCount > 0 ? step.polyline.points()[0].coordinate : step.polyline.coordinate
        return CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    private func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.lowercased() + text.dropFirst()
    }

    /// Shortest distance in meters from a coordinate to any segment of a polyline.
    private func distance(from coordinate: CLLocationCoordinate2D, to polyline: MKPolyline) -> CLLocationDistance {
        let p = MKMapPoint(coordinate)
        let points = polyline.points()
        let count = polyline.pointCount
        guard count > 0 else { return .greatestFiniteMagnitude }
        guard count > 1 else { return p.distance(to: points[0]) }

        var best = CLLocationDistance.greatestFiniteMagnitude
        for i in 0..<(count - 1) {
            let a = points[i], b = points[i + 1]
            let dx = b.x - a.x, dy = b.y - a.y
            let lengthSquared = dx * dx + dy * dy
            var t = lengthSquared == 0 ? 0 : ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared
            t = min(1, max(0, t))
            let projection = MKMapPoint(x: a.x + t * dx, y: a.y + t * dy)
            best = min(best, p.distance(to: projection))
        }
        return best
    }
}
