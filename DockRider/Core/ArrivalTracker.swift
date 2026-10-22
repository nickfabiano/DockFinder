import Foundation

/// Decides from the rider's GPS fixes when the ride is over: at the target dock, or at another
/// station where they docked instead.
struct ArrivalTracker {
    enum Outcome: Equatable {
        case stillRiding
        case arrived
        /// The rider stopped at another station and then walked away from it, so they docked there.
        case dockedElsewhere(Dock)
    }

    struct Fix {
        let coordinate: Coordinate
        /// Meters per second, or negative when the GPS doesn't know.
        let speed: Double
        let time: Date
    }

    /// A fix this close to a dock counts as being at it.
    static let arrivalMeters: Double = 30
    /// Fixes in a row at the target before it counts, so one stray reading can't end the ride early.
    static let arrivalFixes = 2
    /// Anything faster than a brisk walk means the rider is on the bike.
    static let ridingSpeed: Double = 2.2
    /// Walking at least this long and this far from a station they stopped at means they docked there.
    static let dockedWalkSeconds: TimeInterval = 60
    static let dockedWalkMeters: Double = 40

    private var arrivalHits = 0
    private var hitsTargetId: String?
    /// No docking before the rider has actually ridden; rides often start at the pickup station.
    private var hasRidden = false
    private var lastFix: Fix?
    /// A station the rider stopped at, and where and when, until they ride on.
    private var stop: (dock: Dock, coordinate: Coordinate, time: Date)?

    /// True while the rider seems to have stopped at another station and hasn't ridden on, so being
    /// off the route probably means walking away, not a wrong turn.
    var mayHaveDocked: Bool { stop != nil }

    mutating func update(_ fix: Fix, target: Dock, stations: [Dock]) -> Outcome {
        let measured: Double? = fix.speed >= 0 ? fix.speed : nil
        let speed = measured ?? lastFix.flatMap { Self.speed(from: $0, to: fix) }
        lastFix = fix

        if hitsTargetId != target.id {
            hitsTargetId = target.id
            arrivalHits = 0
        }
        if fix.coordinate.distance(to: target.coordinate) <= Self.arrivalMeters {
            arrivalHits += 1
            stop = nil
            return arrivalHits >= Self.arrivalFixes ? .arrived : .stillRiding
        }
        arrivalHits = 0

        if let speed, speed > Self.ridingSpeed {
            // A speed worked out from two jumpy Wi-Fi fixes can look like riding while the rider stands at
            // the pickup, so only the GPS's own speed counts as having ridden. Either one ends a stop.
            if measured != nil { hasRidden = true }
            stop = nil
            return .stillRiding
        }
        if let stop {
            let elapsed = fix.time.timeIntervalSince(stop.time)
            let walked = fix.coordinate.distance(to: stop.coordinate)
            // Long enough, far enough, and never faster on average than walking.
            if elapsed >= Self.dockedWalkSeconds, walked >= Self.dockedWalkMeters, walked / elapsed <= Self.ridingSpeed {
                return .dockedElsewhere(stop.dock)
            }
        } else if hasRidden, speed != nil, let dock = Self.station(near: fix.coordinate, in: stations, excluding: target.id) {
            stop = (dock: dock, coordinate: fix.coordinate, time: fix.time)
        }
        return .stillRiding
    }

    private static func speed(from previous: Fix, to fix: Fix) -> Double? {
        let seconds = fix.time.timeIntervalSince(previous.time)
        guard seconds > 0 else { return nil }
        return fix.coordinate.distance(to: previous.coordinate) / seconds
    }

    /// The closest station within `arrivalMeters`, other than the target.
    private static func station(near coordinate: Coordinate, in stations: [Dock], excluding targetId: String) -> Dock? {
        var best: Dock?
        var bestMeters = arrivalMeters
        for station in stations where station.id != targetId {
            let meters = station.coordinate.distance(to: coordinate)
            if meters <= bestMeters {
                best = station
                bestMeters = meters
            }
        }
        return best
    }
}
