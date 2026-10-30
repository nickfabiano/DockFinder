import XCTest
@testable import DockRider

final class BikeFinderTests: XCTestCase {
    let rider = Coordinate(latitude: 40.7359, longitude: -73.9911)

    func dock(_ id: String, metersNorth: Double, bikes: Int, ebikes: Int? = 0, renting: Bool = true) -> Dock {
        Dock(id: id, name: "Dock \(id)",
             coordinate: Coordinate(latitude: rider.latitude + metersNorth / 111_000, longitude: rider.longitude),
             capacity: 30, openDocks: 30 - bikes, bikesAvailable: bikes,
             isInstalled: true, isReturning: true, lastReported: nil, ebikesAvailable: ebikes, isRenting: renting)
    }

    func testNearestDocksWithBikesComeFirst() {
        let docks = [dock("far", metersNorth: 600, bikes: 9), dock("empty", metersNorth: 50, bikes: 0),
                     dock("near", metersNorth: 150, bikes: 2), dock("closed", metersNorth: 80, bikes: 5, renting: false)]
        XCTAssertEqual(BikeFinder.nearest(docks: docks, to: rider, kind: .any).map(\.dock.id), ["near", "far"])
    }

    func testEbikeOnlyListsDocksWithEbikes() {
        let docks = [dock("classic", metersNorth: 100, bikes: 6, ebikes: 0), dock("electric", metersNorth: 300, bikes: 3, ebikes: 2),
                     dock("unknown", metersNorth: 200, bikes: 4, ebikes: nil)]
        XCTAssertEqual(BikeFinder.nearest(docks: docks, to: rider, kind: .ebike).map(\.dock.id), ["electric"])
    }

    func testFarDocksAreLeftOutAndTheListIsShort() {
        let docks = (1...20).map { dock("d\($0)", metersNorth: Double($0) * 100, bikes: 3) }
        let picks = BikeFinder.nearest(docks: docks, to: rider, kind: .any)
        XCTAssertEqual(picks.count, BikeFinder.shownDocks)
        XCTAssertEqual(picks.first?.dock.id, "d1")
        XCTAssertTrue(BikeFinder.nearest(docks: [dock("x", metersNorth: 2_000, bikes: 3)], to: rider, kind: .any).isEmpty)
    }

    func testClassicBikesLeaveOutEbikes() {
        XCTAssertEqual(dock("x", metersNorth: 0, bikes: 5, ebikes: 2).classicBikes, 3)
        XCTAssertEqual(dock("x", metersNorth: 0, bikes: 5, ebikes: nil).classicBikes, 5)
    }
}
