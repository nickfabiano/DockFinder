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
    /// `reporting` is false when the target dropped out of the feed, so there's no count to go by.
    static func targetFull(old: Dock, replacement: DockCandidate, reporting: Bool = true) -> String {
        let oldName = SpokenText.stationName(old.name)
        let newName = SpokenText.stationName(replacement.dock.name)
        let state = reporting ? "is now \(unavailableState(old))" : "isn't reporting right now"
        return "\(oldName) \(state). The next closest dock is \(newName), "
            + "\(SpokenText.distance(replacement.walkMeters)) from your destination, with \(SpokenText.spotsLeft(replacement.dock.openDocks)). "
            + "I'll reroute you there unless you say no."
    }

    /// A dock opened while the rider keeps heading to a target already said to be full (nothing else was open then).
    /// Asked as a question like `targetFull`: the reroute happens unless the rider says no.
    static func dockOpened(_ replacement: DockCandidate, whileFull old: Dock, reporting: Bool = true) -> String {
        let newName = SpokenText.stationName(replacement.dock.name)
        let oldName = SpokenText.stationName(old.name)
        let state = reporting ? "is still \(unavailableState(old))" : "still isn't reporting"
        return "\(newName) just opened up, \(SpokenText.distance(replacement.walkMeters)) from your destination, "
            + "with \(SpokenText.spotsLeft(replacement.dock.openDocks)). \(oldName) \(state), so I'll reroute you there unless you say no."
    }

    /// Said once the reroute happens. Mentions watching the old dock when it's still the closer one and can
    /// be watched: it's in the feed and in service.
    static func rerouted(to pick: DockCandidate, from old: Dock, destination: Coordinate, reporting: Bool = true) -> String {
        let newName = SpokenText.stationName(pick.dock.name)
        if reporting, old.isInstalled, old.coordinate.distance(to: destination) < pick.walkMeters {
            return "Rerouting to \(newName). I'll let you know if \(SpokenText.stationName(old.name)) opens up."
        }
        return "Rerouting to \(newName)."
    }

    /// The target filled and there's nothing open within reach.
    static func everythingFull(old: Dock, reporting: Bool = true) -> String {
        let name = SpokenText.stationName(old.name)
        let opening = reporting
            ? "\(name) is now \(unavailableState(old)), and so are the other docks near your destination."
            : "\(name) isn't reporting right now, and the other docks near your destination are full."
        return "\(opening) Keep going and I'll tell you as soon as one opens up."
    }

    /// The dock feed hasn't loaded for a while, so the counts the app has are old. Said once until it's back.
    static func feedUnreachable(target: Dock?, hasOldCounts: Bool) -> String {
        let consequence: String
        if let target {
            consequence = "so I can't tell if \(SpokenText.stationName(target.name)) fills up"
        } else if hasOldCounts {
            consequence = "so dock counts may be out of date"
        } else {
            consequence = "so I can't pick a dock yet"
        }
        return "I can't reach Citi Bike right now, \(consequence). I'll keep trying."
    }

    /// The full dock the rider kept heading to has room again.
    static func keptDockOpened(_ dock: Dock) -> String {
        "\(SpokenText.stationName(dock.name)) has room again, with \(SpokenText.spotsLeft(dock.openDocks))."
    }

    /// The dock feed loaded again after `feedUnreachable`.
    static let feedBack = "Dock updates are back."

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

    /// Directions to a new target didn't load. `dockMeters` is how far the dock is from the rider, if known.
    static func noDirections(dockMeters: Double?) -> String {
        guard let dockMeters else { return "I can't get directions yet." }
        return "I can't get directions yet. It's \(SpokenText.distance(dockMeters)) away."
    }

    /// As the rider pulls up to a dock down to its last spots: where to go if it won't take the bike.
    static func backupDock(target: Dock, backup: Dock) -> String {
        let spots = target.openDocks == 1 ? "only 1 spot" : "only \(target.openDocks) spots"
        let apart = SpokenText.distance(target.coordinate.distance(to: backup.coordinate))
        return "\(SpokenText.stationName(target.name)) has \(spots). If it won't take your bike, tap Dock broken "
            + "and I'll send you to \(SpokenText.stationName(backup.name)), \(apart) from there."
    }

    /// The rider tapped Dock broken at the target, and this is where they're going instead.
    static func dockBroken(next: DockCandidate) -> String {
        "Sorry about that. The next closest dock is \(SpokenText.stationName(next.dock.name)), "
            + "\(SpokenText.distance(next.walkMeters)) from your destination, with \(SpokenText.spotsLeft(next.dock.openDocks)). Heading there."
    }

    /// The rider tapped Dock broken at the target, and no other dock near the destination is open.
    static func dockBrokenNothingOpen(near place: String) -> String {
        "Sorry about that. There are no other open docks near \(place) right now. I'll keep checking and tell you when one opens."
    }

    /// The rider stopped at a different station and walked off, so the ride is over.
    static func dockedElsewhere(_ dock: Dock, walkMeters: Double) -> String {
        "Looks like you docked at \(SpokenText.stationName(dock.name)), so I've ended the ride. "
            + "Your destination is a \(SpokenText.walkTime(walkMeters))."
    }

    /// "full" when there are no spots, "closed" when it isn't taking bikes, "almost full" otherwise.
    static func unavailableState(_ dock: Dock) -> String {
        if !dock.isInstalled || !dock.isReturning { return "closed" }
        return dock.openDocks == 0 ? "full" : "almost full"
    }
}
