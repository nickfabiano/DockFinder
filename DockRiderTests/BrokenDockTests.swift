import XCTest
@testable import DockRider

final class BrokenDocksTests: XCTestCase {
    let destination = Coordinate(latitude: 40.7359, longitude: -73.9911)

    func dock(_ id: String, metersNorth: Double = 0, open: Int, disabled: Int? = 0) -> Dock {
        Dock(id: id, name: "Dock \(id)",
             coordinate: Coordinate(latitude: destination.latitude + metersNorth / 111_000, longitude: destination.longitude),
             capacity: 30, openDocks: open, bikesAvailable: 30 - open,
             isInstalled: true, isReturning: true, lastReported: nil, disabledDocks: disabled)
    }

    func open(_ id: String, in docks: [Dock]) -> Int? {
        docks.first { $0.id == id }?.openDocks
    }

    func testReportedLastSpotIsNotCountedAndTheAppPicksAnotherDock() {
        var broken = BrokenDocks()
        broken.report(dock("near", open: 1))
        let docks = broken.apply(to: [dock("near", metersNorth: 50, open: 1), dock("next", metersNorth: 200, open: 6)])
        XCTAssertEqual(open("near", in: docks), 0)
        XCTAssertEqual(DockSelector(preferences: .default).rankedCandidates(docks: docks, destination: destination).first?.dock.id, "next")
    }

    func testASpotThatOpensLaterCounts() {
        var broken = BrokenDocks()
        broken.report(dock("near", open: 1))
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 1)])), 0)
        // Someone took a bike, so a working spot opened up.
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 2)])), 1)
    }

    func testSpotsTakenSinceTheReportAreNotHeldAgainstTheDock() {
        var broken = BrokenDocks()
        broken.report(dock("near", open: 3))
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 3)])), 0, "none of the spots the rider saw count")
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 1)])), 0, "two of them were used")
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 2)])), 1, "only one suspect spot is left")
    }

    func testMarkGoesWhenCitiBikeFlagsABrokenDock() {
        var broken = BrokenDocks()
        broken.report(dock("near", open: 2, disabled: 0))
        // Citi Bike's own count now leaves the broken dock out, so taking it off again would hide a working spot.
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 1, disabled: 1)])), 1)
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 1, disabled: 1)])), 1, "and stays gone")
    }

    func testMarkGoesWhenTheStationShowsNoOpenSpots() {
        var broken = BrokenDocks()
        broken.report(dock("near", open: 1, disabled: nil))
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 0, disabled: nil)])), 0)
        // The broken spot was fixed and used, or flagged, so a spot that opens now is a working one.
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 1, disabled: nil)])), 1)
        XCTAssertEqual(broken.reported, ["near"], "the dock is still remembered as reported")
    }

    func testOtherDocksAndAMissingDockAreLeftAlone() {
        var broken = BrokenDocks()
        broken.report(dock("near", open: 1))
        XCTAssertEqual(broken.apply(to: [dock("other", open: 4)]), [dock("other", open: 4)])
        XCTAssertEqual(open("near", in: broken.apply(to: [dock("near", open: 1)])), 0, "the mark survives the dock dropping out of the feed")
    }

    func testBackupHeadsUpWording() {
        let target = Dock(id: "t", name: "W 21 St & 6 Ave", coordinate: destination, capacity: 30, openDocks: 1, bikesAvailable: 29,
                          isInstalled: true, isReturning: true, lastReported: nil)
        let backup = Dock(id: "b", name: "W 22 St & 8 Ave", coordinate: Coordinate(latitude: destination.latitude + 0.001, longitude: destination.longitude),
                          capacity: 30, openDocks: 6, bikesAvailable: 24, isInstalled: true, isReturning: true, lastReported: nil)
        XCTAssertEqual(Announcements.backupDock(target: target, backup: backup),
                       "West 21 Street and 6 Avenue has only 1 spot. If it won't take your bike, tap Dock broken and I'll send you to "
                           + "West 22 Street and 8 Avenue, \(SpokenText.distance(target.coordinate.distance(to: backup.coordinate))) from there.")
        var two = target
        two.openDocks = 2
        XCTAssertTrue(Announcements.backupDock(target: two, backup: backup).hasPrefix("West 21 Street and 6 Avenue has only 2 spots."))
    }

    func testDockBrokenWording() {
        let next = DockCandidate(dock: dock("x", open: 6), walkMeters: 150)
        XCTAssertEqual(Announcements.dockBroken(next: next),
                       "Sorry about that. The next closest dock is Dock x, \(SpokenText.distance(150)) from your destination, with 6 spots left. Heading there.")
        XCTAssertEqual(Announcements.dockBrokenNothingOpen(near: "Union Square Park"),
                       "Sorry about that. There are no other open docks near Union Square Park right now. I'll keep checking and tell you when one opens.")
    }
}
