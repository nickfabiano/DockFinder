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
    private var turns = TurnByTurn(steps: [])
    private var offRouteStrikes = 0
    private var lastOffRouteAt: Date?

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
        turns = TurnByTurn(steps: route.steps.map { step in
            let end = step.polyline.endCoordinate
            return TurnByTurn.Step(instructions: step.instructions,
                                   maneuverPoint: Coordinate(latitude: end.latitude, longitude: end.longitude),
                                   distance: step.distance)
        })
        offRouteStrikes = 0
    }

    func clear() {
        route = nil
        turns = TurnByTurn(steps: [])
    }

    /// The next maneuver to announce up front when a route starts, if any.
    var firstInstruction: String? {
        route == nil ? nil : turns.firstInstruction()
    }

    /// The next turn's words, e.g. "Turn right onto Broadway", for the Lock Screen.
    var nextTurn: String? {
        route == nil ? nil : turns.upcoming?.instructions
    }

    /// True once a turn on this route has been called, which makes `firstInstruction` old news.
    var hasAnnouncedTurn: Bool { turns.hasAnnounced }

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

        let rider = Coordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        return turns.update(rider: rider).map(NavigationEvent.instruction)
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

extension MKPolyline {
    /// The last point. A route step's polyline is the road leading up to its maneuver,
    /// so this is where the turn happens.
    var endCoordinate: CLLocationCoordinate2D {
        pointCount > 0 ? points()[pointCount - 1].coordinate : kCLLocationCoordinate2DInvalid
    }
}
