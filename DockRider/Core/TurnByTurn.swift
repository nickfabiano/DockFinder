import Foundation

/// Turn-by-turn progress along a route, kept free of MapKit so it can be unit-tested.
///
/// MapKit route steps each describe the road leading UP TO a maneuver: step 0 is a zero-length
/// start, step 1 runs from the start to the first turn, and the last step ("Arrive at the
/// destination") covers the final stretch. So a step's maneuver happens at the end of its
/// polyline, and its distance is how far you ride before doing it.
struct TurnByTurn {
    struct Step: Equatable {
        let instructions: String
        /// Where the maneuver happens: the last point of the step's polyline.
        let maneuverPoint: Coordinate
        /// Meters ridden from the previous maneuver (or the start) to this one.
        let distance: Double
    }

    static let approachAnnounceMeters: Double = 150
    static let maneuverAnnounceMeters: Double = 35

    /// The maneuvers to announce, in order.
    let maneuvers: [Step]
    private var nextIndex = 0
    private var announcedApproach: Set<Int> = []
    /// True once `update` has said anything, so the up-front first instruction is out of date.
    private(set) var hasAnnounced = false

    /// `steps` in MapKit order, starting with step 0.
    init(steps: [Step]) {
        var maneuvers: [Step] = []
        var carried = 0.0
        for (index, step) in steps.enumerated() {
            // Step 0 is "start on route", not a turn, and a step without words has nothing to say.
            // Their distance still counts toward the next turn.
            guard index > 0, !step.instructions.isEmpty else {
                carried += step.distance
                continue
            }
            maneuvers.append(Step(instructions: step.instructions, maneuverPoint: step.maneuverPoint, distance: carried + step.distance))
            carried = 0
        }
        self.maneuvers = maneuvers
    }

    /// The first maneuver, to say up front when the route starts: "In 400 feet, turn left onto 6th Ave".
    func firstInstruction(locale: Locale = .current) -> String? {
        guard let first = maneuvers.first else { return nil }
        return "In \(SpokenText.distance(first.distance, locale: locale)), \(Self.lowercasedFirst(first.instructions))"
    }

    /// The next maneuver the rider hasn't reached yet.
    var upcoming: Step? {
        nextIndex < maneuvers.count ? maneuvers[nextIndex] : nil
    }

    /// Call with each new position. Returns what to say, if anything: a heads-up about 150 m before
    /// a maneuver, then the maneuver itself about 35 m before it.
    mutating func update(rider: Coordinate, locale: Locale = .current) -> String? {
        // Skip past any maneuvers the rider has already passed.
        while nextIndex + 1 < maneuvers.count,
              rider.distance(to: maneuvers[nextIndex + 1].maneuverPoint) < rider.distance(to: maneuvers[nextIndex].maneuverPoint),
              rider.distance(to: maneuvers[nextIndex + 1].maneuverPoint) < Self.approachAnnounceMeters {
            nextIndex += 1
        }
        guard nextIndex < maneuvers.count else { return nil }

        let maneuver = maneuvers[nextIndex]
        let distanceToManeuver = rider.distance(to: maneuver.maneuverPoint)
        if distanceToManeuver <= Self.maneuverAnnounceMeters {
            nextIndex += 1
            hasAnnounced = true
            return maneuver.instructions
        }
        if distanceToManeuver <= Self.approachAnnounceMeters, !announcedApproach.contains(nextIndex) {
            announcedApproach.insert(nextIndex)
            // Skip the heads-up when the previous maneuver was moments ago; the "now" call is enough.
            if maneuver.distance > Self.approachAnnounceMeters * 1.5 {
                hasAnnounced = true
                return "In \(SpokenText.distance(distanceToManeuver, locale: locale)), \(Self.lowercasedFirst(maneuver.instructions))"
            }
        }
        return nil
    }

    private static func lowercasedFirst(_ text: String) -> String {
        guard let first = text.first else { return text }
        return first.lowercased() + text.dropFirst()
    }
}
