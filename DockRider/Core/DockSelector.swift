import Foundation

/// Rider-tunable knobs for choosing and switching docks. Persisted by `PreferencesStore`.
struct DockPreferences: Equatable, Codable {
    /// Docks farther than this from the destination are only used when nothing closer is open.
    var maxWalkMeters: Double = 500
    /// A dock needs at least this many open spots to be suggested.
    var minOpenDocks: Int = 1
    /// At or below this many open spots, the target dock is checked more often.
    var lowDockThreshold: Int = 2
    /// An open dock that wasn't full before is only offered when it's at least this much closer.
    /// (A watched full dock that opens up is always offered.)
    var rerouteImprovementMeters: Double = 100
    /// Once the rider is this close to the target dock, stop offering "closer dock" switches.
    var lockInDistanceMeters: Double = 150
    /// Seconds between spoken status updates. 0 turns them off.
    var statusIntervalSeconds: Double = 180
    /// How long to listen for "yes"/"no" after a reroute question.
    var listenSeconds: Double = 7
    /// Speak turn-by-turn directions as well as dock updates.
    var speakDirections: Bool = true

    static let `default` = DockPreferences()
}

/// A target the rider keeps heading to although it can't take a bike right now.
struct KeptTarget: Equatable {
    let dockId: String
    /// True when the rider said no to a reroute; false when nothing else was open to reroute to.
    let riderSaidNo: Bool
}

struct DockCandidate: Equatable {
    let dock: Dock
    /// Straight-line distance from the dock to the destination.
    let walkMeters: Double
}

enum DockDecision: Equatable {
    /// Keep heading where you are heading.
    case noChange
    /// There is no current target and nothing accepts returns nearby.
    case noDockAvailable
    /// First pick for a new ride. `closerFullDocks` are the docks nearer the destination
    /// that are full right now; they're watched in case they open up.
    case initial(DockCandidate, closerFullDocks: [Dock])
    /// The target filled up or stopped accepting returns. `replacement` is the next closest
    /// open dock, or nil if nothing is open.
    case targetUnavailable(old: Dock, replacement: DockCandidate?)
    /// A dock closer to the destination has room. `wasFull` means it's one of the watched
    /// full docks that just opened up.
    case betterDockAvailable(current: DockCandidate, better: DockCandidate, wasFull: Bool)
    /// The target still can't take a bike, the rider is keeping it, and nothing new has opened up.
    case keepingFullTarget
}

/// Pure decision logic: given the latest dock snapshot, where should the rider go?
struct DockSelector {
    var preferences: DockPreferences

    /// Farthest a fallback dock may be when nothing is inside `maxWalkMeters`.
    static let fallbackRadiusMeters: Double = 2_000
    /// How often to re-check docks normally, and when the target is down to its last spots.
    static let normalRefreshSeconds: TimeInterval = 30
    static let fastRefreshSeconds: TimeInterval = 10

    func candidate(for dock: Dock, destination: Coordinate) -> DockCandidate {
        DockCandidate(dock: dock, walkMeters: dock.coordinate.distance(to: destination))
    }

    /// Whether the app would send a rider to this dock right now.
    func isUsable(_ dock: Dock) -> Bool {
        dock.acceptsReturns && dock.openDocks >= preferences.minOpenDocks
    }

    /// Docks a rider could return to, closest to the destination first. Falls back to docks
    /// beyond `maxWalkMeters` (up to `fallbackRadiusMeters`) only if none are inside it.
    func rankedCandidates(docks: [Dock], destination: Coordinate, excluding excluded: Set<String> = []) -> [DockCandidate] {
        let eligible = docks
            .filter { isUsable($0) && !excluded.contains($0.id) }
            .map { candidate(for: $0, destination: destination) }
        let nearby = eligible.filter { $0.walkMeters <= preferences.maxWalkMeters }
        let pool = nearby.isEmpty ? eligible.filter { $0.walkMeters <= Self.fallbackRadiusMeters } : nearby
        return pool.sorted { $0.walkMeters < $1.walkMeters }
    }

    /// Docks closer to the destination than `target` that can't take a bike right now
    /// (full, or below the minimum), closest first. These are the ones worth watching:
    /// if someone takes a bike from one, it becomes the better place to go.
    /// When the target is a fallback beyond `maxWalkMeters`, every full dock closer than it counts,
    /// including the one the rider was just rerouted away from.
    /// Out-of-service docks are left out, since they won't open up mid-ride.
    func fullDocksCloser(than target: Dock?, docks: [Dock], destination: Coordinate) -> [Dock] {
        let limit = target.map { $0.coordinate.distance(to: destination) } ?? preferences.maxWalkMeters
        return docks
            .filter { $0.isInstalled && !isUsable($0) && $0.id != target?.id }
            .map { (dock: $0, walk: $0.coordinate.distance(to: destination)) }
            .filter { $0.walk < limit }
            .sorted { $0.walk < $1.walk }
            .map { $0.dock }
    }

    /// Check more often while the target is down to its last few spots, so a fill-up is caught quickly.
    func refreshInterval(target: Dock?) -> TimeInterval {
        guard let target, target.openDocks <= preferences.lowDockThreshold else { return Self.normalRefreshSeconds }
        return Self.fastRefreshSeconds
    }

    /// - Parameters:
    ///   - currentTarget: the last known snapshot of the dock the rider is heading to, if any.
    ///   - riderLocation: used to stop offering switches once the rider is nearly there.
    ///   - declined: docks the rider already said no to on this ride.
    ///   - watched: ids from `fullDocksCloser` on the previous check; one of these opening up is always offered.
    ///   - kept: the target the rider chose to keep heading to although it couldn't take a bike, if any.
    func evaluate(currentTarget: Dock?,
                  docks: [Dock],
                  destination: Coordinate,
                  riderLocation: Coordinate?,
                  declined: Set<String> = [],
                  watched: Set<String> = [],
                  kept: KeptTarget? = nil) -> DockDecision {
        guard let currentTarget else {
            guard let best = rankedCandidates(docks: docks, destination: destination).first else {
                return .noDockAvailable
            }
            return .initial(best, closerFullDocks: fullDocksCloser(than: best.dock, docks: docks, destination: destination))
        }

        let fresh = docks.first { $0.id == currentTarget.id }
        guard let fresh, fresh.acceptsReturns else {
            let old = fresh ?? currentTarget
            let replacement = rankedCandidates(docks: docks, destination: destination, excluding: [currentTarget.id]).first
            guard let kept, kept.dockId == currentTarget.id else {
                return .targetUnavailable(old: old, replacement: replacement)
            }
            guard kept.riderSaidNo else {
                // Nothing was open when it filled, and the rider was told they'd hear as soon as one opens.
                guard let replacement else { return .keepingFullTarget }
                return .targetUnavailable(old: old, replacement: replacement)
            }
            // The rider said no to rerouting. A dock closer than the one they're keeping that opens up is
            // still offered (switching only on yes), but not one they turned down or one farther away.
            // No lock-in here: a full dock is no place to arrive at.
            let current = candidate(for: old, destination: destination)
            guard let better = rankedCandidates(docks: docks, destination: destination, excluding: declined.union([old.id])).first,
                  better.walkMeters < current.walkMeters else {
                return .keepingFullTarget
            }
            return .betterDockAvailable(current: current, better: better, wasFull: watched.contains(better.dock.id))
        }

        if let riderLocation, riderLocation.distance(to: fresh.coordinate) <= preferences.lockInDistanceMeters {
            return .noChange
        }

        let current = candidate(for: fresh, destination: destination)
        let excluded = declined.union([fresh.id])
        guard let best = rankedCandidates(docks: docks, destination: destination, excluding: excluded).first,
              best.walkMeters < current.walkMeters else {
            return .noChange
        }
        let wasFull = watched.contains(best.dock.id)
        if wasFull || best.walkMeters <= current.walkMeters - preferences.rerouteImprovementMeters {
            return .betterDockAvailable(current: current, better: best, wasFull: wasFull)
        }
        return .noChange
    }
}
