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

        // Find a bike shows classic bikes as all bikes minus e-bikes, so e-bikes must be part of the bike count.
        let withEbikeCount = docks.filter { $0.ebikesAvailable != nil }
        let moreEbikesThanBikes = withEbikeCount.filter { ($0.ebikesAvailable ?? 0) > $0.bikesAvailable }
        print("Bikes: \(docks.reduce(0) { $0 + $1.bikesAvailable }) available, \(withEbikeCount.reduce(0) { $0 + ($1.ebikesAvailable ?? 0) }) e-bikes, "
              + "\(withEbikeCount.count) stations with an e-bike count, \(moreEbikesThanBikes.count) with more e-bikes than bikes")
        XCTAssertFalse(withEbikeCount.isEmpty, "Citi Bike's feed should count e-bikes")
        XCTAssertTrue(moreEbikesThanBikes.isEmpty, "e-bikes should be counted in the bike count: \(moreEbikesThanBikes.prefix(3).map(\.name))")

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

    /// The feed changes about once a minute, so back-to-back checks should get "not modified"
    /// and cost almost no data instead of another megabyte.
    func testRepeatChecksSkipUnchangedData() async throws {
        let client = GBFSClient()
        let first: [StationStatus]
        do {
            first = try await client.stationStatus().stations
        } catch let error as URLError {
            throw XCTSkip("Citi Bike feed unreachable: \(error.localizedDescription)")
        }
        let firstBytes = await client.bytesDownloaded

        // Two repeats, in case the feed happens to change between the first two checks.
        var repeats: [[StationStatus]] = []
        for _ in 0..<2 {
            repeats.append(try await client.stationStatus().stations)
        }
        let repeatBytes = await client.bytesDownloaded - firstBytes
        let notModified = await client.notModifiedCount
        print("Repeat check: first check \(firstBytes) bytes, next 2 checks \(repeatBytes) bytes, \(notModified) not modified")

        XCTAssertGreaterThanOrEqual(notModified, 1, "an unchanged feed should come back as not modified")
        XCTAssertLessThan(repeatBytes, firstBytes * 2, "unchanged checks shouldn't download the feed again")
        XCTAssertTrue(repeats.allSatisfy { $0.count > first.count / 2 }, "a not-modified check still returns every dock")
    }
}
