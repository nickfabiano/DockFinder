import Foundation

/// Docks with a bike to rent near the rider, nearest first, for getting a bike before the ride.
enum BikeFinder {
    enum Kind: Hashable {
        case any
        case ebike
    }

    struct Pick: Equatable {
        let dock: Dock
        /// Straight-line distance from the rider.
        let walkMeters: Double
    }

    /// Docks farther than this from the rider aren't listed.
    static let searchMeters: Double = 1_500
    static let shownDocks = 8

    static func nearest(docks: [Dock], to rider: Coordinate, kind: Kind) -> [Pick] {
        Array(docks
            .filter { offers($0, kind) }
            .map { Pick(dock: $0, walkMeters: $0.coordinate.distance(to: rider)) }
            .filter { $0.walkMeters <= searchMeters }
            .sorted { $0.walkMeters < $1.walkMeters }
            .prefix(shownDocks))
    }

    static func offers(_ dock: Dock, _ kind: Kind) -> Bool {
        guard dock.isInstalled, dock.isRenting else { return false }
        switch kind {
        case .any: return dock.bikesAvailable > 0
        case .ebike: return (dock.ebikesAvailable ?? 0) > 0
        }
    }
}
