import Foundation

/// Everything the app says about docks, in one place so the wording can be tested.
enum Announcements {
    /// Start of a ride. If the closest docks are full, say so, then name the next closest open one.
    static func initialPick(_ pick: DockCandidate, closerFull: [Dock]) -> String {
        let name = SpokenText.stationName(pick.dock.name)
        let details = "\(SpokenText.distance(pick.walkMeters)) from your destination, with \(SpokenText.spotsLeft(pick.dock.openDocks))"
        guard let closest = closerFull.first else {
            return "Heading to \(name), \(details)."
        }
        let closestName = SpokenText.stationName(closest.name)
        let opening: String
        if closerFull.count == 1 {
            opening = "\(closestName), the closest dock to your destination, is \(unavailableState(closest))."
        } else {
            opening = "The \(closerFull.count) closest docks to your destination are full."
        }
        return "\(opening) The next closest dock is \(name), \(details). Heading there. I'll let you know if \(closestName) opens up."
    }

    /// The target filled up. Asked as a question: the reroute happens unless the rider says no.
    static func targetFull(old: Dock, replacement: DockCandidate) -> String {
        let oldName = SpokenText.stationName(old.name)
        let newName = SpokenText.stationName(replacement.dock.name)
        return "\(oldName) is now \(unavailableState(old)). The next closest dock is \(newName), "
            + "\(SpokenText.distance(replacement.walkMeters)) from your destination, with \(SpokenText.spotsLeft(replacement.dock.openDocks)). "
            + "I'll reroute you there unless you say no."
    }

    /// Said once the reroute happens. Mentions watching the old dock when it's still the closer one.
    static func rerouted(to pick: DockCandidate, from old: Dock, destination: Coordinate) -> String {
        let newName = SpokenText.stationName(pick.dock.name)
        if old.coordinate.distance(to: destination) < pick.walkMeters {
            return "Rerouting to \(newName). I'll let you know if \(SpokenText.stationName(old.name)) opens up."
        }
        return "Rerouting to \(newName)."
    }

    /// The target filled and there's nothing open within reach.
    static func everythingFull(old: Dock) -> String {
        "\(SpokenText.stationName(old.name)) is now \(unavailableState(old)), and so are the other docks near your destination. "
            + "Keep going and I'll tell you as soon as one opens up."
    }

    /// A closer dock has room. Asked as a question: switching only happens on "yes".
    static func closerDockOpened(_ better: DockCandidate, current: DockCandidate, wasFull: Bool) -> String {
        let name = SpokenText.stationName(better.dock.name)
        let saved = SpokenText.distance(current.walkMeters - better.walkMeters)
        let spots = SpokenText.spotsLeft(better.dock.openDocks)
        if wasFull {
            return "\(name) just opened up, with \(spots). It's \(saved) closer to your destination. Want to switch? Say yes or no."
        }
        return "A dock opened up at \(name), \(saved) closer to your destination, with \(spots). Want to switch? Say yes or no."
    }

    /// The target's open spots changed. Returns nil when it isn't worth saying.
    static func spotsChanged(_ dock: Dock, from previous: Int, lowThreshold: Int) -> String? {
        let now = dock.openDocks
        guard now != previous else { return nil }
        let name = SpokenText.stationName(dock.name)
        if now < previous, now <= lowThreshold {
            let checking = previous > lowThreshold ? " I'm checking it more often now." : ""
            let remaining = now == 1 ? "its last spot" : "\(now) spots"
            return "Heads up, \(name) is down to \(remaining).\(checking)"
        }
        if previous <= lowThreshold, now > lowThreshold {
            return "\(name) now has \(SpokenText.openDocks(now))."
        }
        return nil
    }

    /// "full" when there are no spots, "closed" when it isn't taking bikes, "almost full" otherwise.
    static func unavailableState(_ dock: Dock) -> String {
        if !dock.isInstalled || !dock.isReturning { return "closed" }
        return dock.openDocks == 0 ? "full" : "almost full"
    }
}
