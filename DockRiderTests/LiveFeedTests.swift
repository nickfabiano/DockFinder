import XCTest
@testable import DockRider

/// Runs the real pipeline against Citi Bike's live feed: download, decode, merge, pick a dock.
/// Skipped (not failed) when the machine has no network.
final class LiveFeedTests: XCTestCase {
    let unionSquare = Coordinate(latitude: 40.7359, longitude: -73.9911)

    func testLiveFeedDecodesAndPicksADock() async throws {
        let client = GBFSClient()
        let information: [StationInformation]
        let status: (stations: [StationStatus], ttl: TimeInterval)
        do {
            information = try await client.stationInformation()
            status = try await client.stationStatus()
        } catch let error as URLError {
            throw XCTSkip("Citi Bike feed unreachable: \(error.localizedDescription)")
        }

        let docks = Dock.merge(information: information, status: status.stations)
        let returnable = docks.filter(\.acceptsReturns)
        print("Live feed: \(information.count) stations, \(status.stations.count) statuses, \(docks.count) merged, "
              + "\(returnable.count) taking bikes, ttl \(Int(status.ttl))s")

        XCTAssertGreaterThan(information.count, 500, "Citi Bike has well over 500 stations")
        XCTAssertGreaterThan(Double(docks.count), Double(information.count) * 0.8, "most stations should have a status")
        XCTAssertFalse(returnable.isEmpty, "some docks should be taking bikes")

        // Every station should sit in or around New York City.
        let outside = docks.filter { !(40.4...41.1).contains($0.coordinate.latitude) || !(-74.4 ... -73.6).contains($0.coordinate.longitude) }
        XCTAssertTrue(outside.isEmpty, "stations outside NYC: \(outside.prefix(3).map(\.name))")

        let selector = DockSelector(preferences: .default)
        guard case .initial(let pick, let closerFull) = selector.evaluate(
            currentTarget: nil, docks: docks, destination: unionSquare, riderLocation: nil) else {
            return XCTFail("expected a dock near Union Square")
        }
        print("Union Square pick: \(pick.dock.name), \(pick.dock.openDocks) open, \(Int(pick.walkMeters)) m away; "
              + "\(closerFull.count) closer docks full")
        print("Spoken: \(Announcements.initialPick(pick, closerFull: closerFull))")
        XCTAssertLessThan(pick.walkMeters, DockSelector.fallbackRadiusMeters)
        XCTAssertTrue(pick.dock.acceptsReturns)
    }
}
