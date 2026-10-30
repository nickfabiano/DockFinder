import Foundation

/// A latitude/longitude pair that doesn't depend on CoreLocation, so the dock logic
/// stays pure and unit-testable.
struct Coordinate: Equatable, Hashable, Codable {
    var latitude: Double
    var longitude: Double

    /// Great-circle distance in meters (haversine).
    func distance(to other: Coordinate) -> Double {
        let r = 6_371_000.0
        let lat1 = latitude * .pi / 180
        let lat2 = other.latitude * .pi / 180
        let dLat = (other.latitude - latitude) * .pi / 180
        let dLon = (other.longitude - longitude) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2) + cos(lat1) * cos(lat2) * sin(dLon / 2) * sin(dLon / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }
}

/// A Citi Bike station merged from station_information + station_status.
struct Dock: Identifiable, Equatable, Hashable {
    let id: String
    let name: String
    let coordinate: Coordinate
    let capacity: Int?
    var openDocks: Int
    var bikesAvailable: Int
    var isInstalled: Bool
    var isReturning: Bool
    var lastReported: Date?
    /// Docks Citi Bike knows are broken, if the feed says.
    var disabledDocks: Int? = nil
    /// E-bikes ready to rent, if the feed says. Counted in `bikesAvailable` too.
    var ebikesAvailable: Int? = nil
    /// False when the station isn't renting bikes out right now.
    var isRenting = true

    /// Bikes ready to rent that aren't e-bikes.
    var classicBikes: Int { max(0, bikesAvailable - (ebikesAvailable ?? 0)) }

    /// True when a rider could end a trip here right now.
    var acceptsReturns: Bool { isInstalled && isReturning && openDocks > 0 }

    static func merge(information: [StationInformation], status: [StationStatus]) -> [Dock] {
        let statusById = Dictionary(status.map { ($0.stationId, $0) }, uniquingKeysWith: { a, _ in a })
        return information.compactMap { info in
            guard let s = statusById[info.stationId] else { return nil }
            return Dock(
                id: info.stationId,
                name: info.name,
                coordinate: Coordinate(latitude: info.lat, longitude: info.lon),
                capacity: info.capacity,
                openDocks: s.numDocksAvailable,
                bikesAvailable: s.numBikesAvailable,
                isInstalled: s.isInstalled,
                isReturning: s.isReturning,
                lastReported: s.lastReported,
                disabledDocks: s.numDocksDisabled,
                ebikesAvailable: s.numEbikesAvailable,
                isRenting: s.isRenting
            )
        }
    }
}
