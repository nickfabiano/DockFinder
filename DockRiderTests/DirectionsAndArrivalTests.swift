import MapKit
import XCTest
@testable import DockRider

/// A point `north` and `east` meters from Union Square-ish.
private func point(north: Double, east: Double = 0) -> Coordinate {
    let origin = Coordinate(latitude: 40.7359, longitude: -73.9911)
    let metersPerDegree = 111_195.0
    return Coordinate(latitude: origin.latitude + north / metersPerDegree,
                      longitude: origin.longitude + east / (metersPerDegree * cos(origin.latitude * .pi / 180)))
}

final class TurnByTurnTests: XCTestCase {
    let metric = Locale(identifier: "en_GB")

    /// In MapKit's order: a zero-length start, 400 m north to a right turn, 100 m east to a left turn,
    /// then 300 m north to the dock. Each step ends where its maneuver happens.
    var steps: [TurnByTurn.Step] {
        [
            .init(instructions: "", maneuverPoint: point(north: 0), distance: 0),
            .init(instructions: "Turn right onto E 17th St", maneuverPoint: point(north: 400), distance: 400),
            .init(instructions: "Turn left onto Broadway", maneuverPoint: point(north: 400, east: 100), distance: 100),
            .init(instructions: "Arrive at the destination", maneuverPoint: point(north: 700, east: 100), distance: 300),
        ]
    }

    func testFirstInstructionGivesTheDistanceToTheFirstTurn() {
        XCTAssertEqual(TurnByTurn(steps: steps).firstInstruction(locale: metric), "In 400 meters, turn right onto E 17th St")
    }

    func testEachTurnIsCalledAtItsOwnCornerNotTheOneBefore() {
        var turns = TurnByTurn(steps: steps)
        XCTAssertNil(turns.update(rider: point(north: 0), locale: metric), "nothing to say at the start; the first turn is 400 m away")
        XCTAssertNil(turns.update(rider: point(north: 200), locale: metric))
        XCTAssertEqual(turns.update(rider: point(north: 260), locale: metric), "In 150 meters, turn right onto E 17th St")
        XCTAssertNil(turns.update(rider: point(north: 300), locale: metric), "the heads-up is said once")
        XCTAssertEqual(turns.update(rider: point(north: 380), locale: metric), "Turn right onto E 17th St")
        // Broadway comes only 100 m after the last turn, so it gets no separate heads-up.
        XCTAssertNil(turns.update(rider: point(north: 400, east: 20), locale: metric))
        XCTAssertEqual(turns.update(rider: point(north: 400, east: 70), locale: metric), "Turn left onto Broadway")
        XCTAssertNil(turns.update(rider: point(north: 500, east: 100), locale: metric))
        XCTAssertEqual(turns.update(rider: point(north: 560, east: 100), locale: metric), "In 150 meters, arrive at the destination")
        XCTAssertEqual(turns.update(rider: point(north: 680, east: 100), locale: metric), "Arrive at the destination")
        XCTAssertNil(turns.update(rider: point(north: 700, east: 100), locale: metric))
    }

    func testUpcomingTurnMovesOnOnceItIsCalled() {
        var turns = TurnByTurn(steps: steps)
        XCTAssertEqual(turns.upcoming?.instructions, "Turn right onto E 17th St")
        XCTAssertNotNil(turns.update(rider: point(north: 260), locale: metric))
        XCTAssertEqual(turns.upcoming?.instructions, "Turn right onto E 17th St", "a heads-up isn't the turn itself")
        XCTAssertNotNil(turns.update(rider: point(north: 380), locale: metric))
        XCTAssertEqual(turns.upcoming?.instructions, "Turn left onto Broadway")
        _ = turns.update(rider: point(north: 400, east: 70), locale: metric)
        _ = turns.update(rider: point(north: 680, east: 100), locale: metric)
        XCTAssertNil(turns.upcoming, "nothing left after arriving")
    }

    func testFirstInstructionGoesStaleOnceATurnIsCalled() {
        var turns = TurnByTurn(steps: steps)
        XCTAssertNil(turns.update(rider: point(north: 0), locale: metric))
        XCTAssertFalse(turns.hasAnnounced, "the up-front first turn is still news")
        XCTAssertNotNil(turns.update(rider: point(north: 260), locale: metric))
        XCTAssertTrue(turns.hasAnnounced)
    }

    func testSkipsATurnTheRiderAlreadyMade() {
        var turns = TurnByTurn(steps: steps)
        // No fixes came in around the first corner; the rider is already heading for Broadway.
        XCTAssertNil(turns.update(rider: point(north: 400, east: 60), locale: metric))
        XCTAssertEqual(turns.update(rider: point(north: 400, east: 70), locale: metric), "Turn left onto Broadway")
    }

    func testStartAndWordlessStepsCountTowardTheNextTurn() {
        let turns = TurnByTurn(steps: [
            .init(instructions: "Start on 5th Ave", maneuverPoint: point(north: 0), distance: 20),
            .init(instructions: "Turn right onto E 17th St", maneuverPoint: point(north: 400), distance: 380),
            .init(instructions: "", maneuverPoint: point(north: 400, east: 50), distance: 50),
            .init(instructions: "Turn left onto Broadway", maneuverPoint: point(north: 400, east: 100), distance: 50),
        ])
        XCTAssertEqual(turns.maneuvers.map(\.instructions), ["Turn right onto E 17th St", "Turn left onto Broadway"])
        XCTAssertEqual(turns.maneuvers.map(\.distance), [400, 100])
    }

    func testRouteWithoutTurnsSaysNothing() {
        var turns = TurnByTurn(steps: [])
        XCTAssertNil(turns.firstInstruction(locale: metric))
        XCTAssertNil(turns.update(rider: point(north: 0), locale: metric))
    }

    func testRouteStepManeuverIsAtTheEndOfItsPolyline() {
        let road = [CLLocationCoordinate2D(latitude: 40.7359, longitude: -73.9911),
                    CLLocationCoordinate2D(latitude: 40.7377, longitude: -73.9911),
                    CLLocationCoordinate2D(latitude: 40.7395, longitude: -73.9900)]
        let end = MKPolyline(coordinates: road, count: road.count).endCoordinate
        XCTAssertEqual(end.latitude, 40.7395, accuracy: 1e-6)
        XCTAssertEqual(end.longitude, -73.9900, accuracy: 1e-6)
    }
}

final class ArrivalTrackerTests: XCTestCase {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func dock(_ id: String, north: Double) -> Dock {
        Dock(id: id, name: id, coordinate: point(north: north), capacity: 30, openDocks: 5, bikesAvailable: 25,
             isInstalled: true, isReturning: true, lastReported: nil)
    }

    func fix(north: Double, east: Double = 0, speed: Double, at seconds: TimeInterval) -> ArrivalTracker.Fix {
        ArrivalTracker.Fix(coordinate: point(north: north, east: east), speed: speed, time: start.addingTimeInterval(seconds))
    }

    func testOneStrayFixAtTheDockDoesNotEndTheRide() {
        var tracker = ArrivalTracker()
        let target = dock("target", north: 1_000)
        XCTAssertEqual(tracker.update(fix(north: 600, speed: 5, at: 0), target: target, stations: [target]), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 990, speed: 5, at: 1), target: target, stations: [target]), .stillRiding,
                       "one reading a block early could be wrong")
        XCTAssertEqual(tracker.update(fix(north: 700, speed: 5, at: 2), target: target, stations: [target]), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 980, speed: 3, at: 60), target: target, stations: [target]), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 990, speed: 1, at: 62), target: target, stations: [target]), .arrived)
    }

    func testArrivalCountStartsOverForANewTarget() {
        var tracker = ArrivalTracker()
        let first = dock("first", north: 1_000)
        let second = dock("second", north: 1_010)
        XCTAssertEqual(tracker.update(fix(north: 1_000, speed: 2, at: 0), target: first, stations: []), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 1_005, speed: 1, at: 2), target: second, stations: []), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 1_008, speed: 1, at: 4), target: second, stations: []), .arrived)
    }

    func testDockingAtAnotherStationAndWalkingOffEndsTheRide() {
        var tracker = ArrivalTracker()
        let target = dock("target", north: 1_500)
        let other = dock("other", north: 500)
        let stations = [target, other]
        XCTAssertEqual(tracker.update(fix(north: 300, speed: 5, at: 0), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 495, speed: 0.5, at: 40), target: target, stations: stations), .stillRiding)
        XCTAssertTrue(tracker.mayHaveDocked, "being off the route now is walking, not a wrong turn")
        XCTAssertEqual(tracker.update(fix(north: 495, east: 40, speed: 1.3, at: 80), target: target, stations: stations), .stillRiding,
                       "not walking long enough yet")
        XCTAssertEqual(tracker.update(fix(north: 495, east: 80, speed: 1.3, at: 105), target: target, stations: stations),
                       .dockedElsewhere(other))
    }

    func testStoppingAtALightNextToAStationIsNotDocking() {
        var tracker = ArrivalTracker()
        let target = dock("target", north: 1_500)
        let stations = [target, dock("corner", north: 500)]
        XCTAssertEqual(tracker.update(fix(north: 300, speed: 5, at: 0), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 495, speed: 0, at: 30), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 520, speed: 4, at: 75), target: target, stations: stations), .stillRiding)
        XCTAssertFalse(tracker.mayHaveDocked, "riding on clears the stop")
        XCTAssertEqual(tracker.update(fix(north: 560, speed: 2, at: 140), target: target, stations: stations), .stillRiding)
    }

    func testWalkingABikeOutOfThePickupStationIsNotDocking() {
        var tracker = ArrivalTracker()
        let target = dock("target", north: 1_500)
        let stations = [target, dock("pickup", north: 0)]
        XCTAssertEqual(tracker.update(fix(north: 0, speed: 0, at: 0), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 0, east: 40, speed: 1.2, at: 40), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 0, east: 90, speed: 1.2, at: 80), target: target, stations: stations), .stillRiding)
        XCTAssertFalse(tracker.mayHaveDocked)
    }

    func testJumpyFixesWithoutSpeedAtThePickupAreNotRiding() {
        var tracker = ArrivalTracker()
        let target = dock("target", north: 1_500)
        let stations = [target, dock("pickup", north: 0)]
        // Wi-Fi fixes with no speed jump 45 m in a second while the rider is still at the pickup.
        XCTAssertEqual(tracker.update(fix(north: 0, speed: -1, at: 0), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 0, east: 45, speed: -1, at: 1), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 0, speed: 0, at: 5), target: target, stations: stations), .stillRiding)
        XCTAssertFalse(tracker.mayHaveDocked, "a jump between two fixes isn't riding")
        // Walking the bike to the corner doesn't end the ride.
        XCTAssertEqual(tracker.update(fix(north: 0, east: 50, speed: 1.2, at: 75), target: target, stations: stations), .stillRiding)
    }

    func testRidingOnWithoutSpeedReadingsIsNotDocking() {
        var tracker = ArrivalTracker()
        let target = dock("target", north: 1_500)
        let stations = [target, dock("corner", north: 500)]
        XCTAssertEqual(tracker.update(fix(north: 300, speed: 5, at: 0), target: target, stations: stations), .stillRiding)
        XCTAssertEqual(tracker.update(fix(north: 495, speed: 0.3, at: 30), target: target, stations: stations), .stillRiding)
        // The GPS stops reporting speed, but the fixes are moving at bike pace.
        XCTAssertEqual(tracker.update(fix(north: 560, speed: -1, at: 45), target: target, stations: stations), .stillRiding)
        XCTAssertFalse(tracker.mayHaveDocked)
        XCTAssertEqual(tracker.update(fix(north: 800, speed: -1, at: 100), target: target, stations: stations), .stillRiding)
    }
}

final class LockScreenStateTests: XCTestCase {
    typealias State = RideActivityAttributes.ContentState

    func dock(open: Int, returning: Bool = true) -> Dock {
        Dock(id: "x", name: "W 21 St & 6 Ave", coordinate: point(north: 0), capacity: 30, openDocks: open, bikesAvailable: 30 - open,
             isInstalled: true, isReturning: returning, lastReported: nil)
    }

    func testHeadingShowsTheDockItsSpotsAndTheNextTurn() {
        let state = State(phase: .riding, target: dock(open: 5), nextTurn: "Turn right onto Broadway", countIsOld: false)
        XCTAssertEqual(state, State(stage: .heading, dockName: "W 21 St & 6 Ave", openDocks: 5, dockUnavailable: false,
                                    nextTurn: "Turn right onto Broadway", countIsOld: false))
    }

    func testNoDockYetIsFinding() {
        let state = State(phase: .riding, target: nil, nextTurn: nil, countIsOld: false)
        XCTAssertEqual(state.stage, .finding)
        XCTAssertNil(state.openDocks)
    }

    func testArrivedDropsTheTurn() {
        let state = State(phase: .arrived, target: dock(open: 1), nextTurn: "Arrive at the destination", countIsOld: false)
        XCTAssertEqual(state.stage, .arrived)
        XCTAssertNil(state.nextTurn)
    }

    func testFullOrClosedDockAndOldCountsAreFlagged() {
        XCTAssertTrue(State(phase: .riding, target: dock(open: 0), nextTurn: nil, countIsOld: false).dockUnavailable)
        XCTAssertTrue(State(phase: .riding, target: dock(open: 4, returning: false), nextTurn: nil, countIsOld: false).dockUnavailable)
        XCTAssertTrue(State(phase: .riding, target: dock(open: 4), nextTurn: nil, countIsOld: true).countIsOld)
    }
}

final class DirectionsAnnouncementsTests: XCTestCase {
    func testNoDirections() {
        XCTAssertEqual(Announcements.noDirections(dockMeters: nil), "I can't get directions yet.")
        XCTAssertEqual(Announcements.noDirections(dockMeters: 640), "I can't get directions yet. It's \(SpokenText.distance(640)) away.")
    }

    func testKeptDockHasRoomAgain() {
        let dock = Dock(id: "x", name: "W 21 St & 6 Ave", coordinate: point(north: 0), capacity: 30, openDocks: 1, bikesAvailable: 29,
                        isInstalled: true, isReturning: true, lastReported: nil)
        XCTAssertEqual(Announcements.keptDockOpened(dock), "West 21 Street and 6 Avenue has room again, with 1 spot left.")
    }

    func testDockedElsewhere() {
        let dock = Dock(id: "x", name: "W 22 St & 8 Ave", coordinate: point(north: 0), capacity: 30, openDocks: 4, bikesAvailable: 26,
                        isInstalled: true, isReturning: true, lastReported: nil)
        XCTAssertEqual(Announcements.dockedElsewhere(dock, walkMeters: 312),
                       "Looks like you docked at West 22 Street and 8 Avenue, so I've ended the ride. Your destination is a 4 minute walk.")
    }
}
