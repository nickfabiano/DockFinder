import XCTest
@testable import DockRider

final class DockSelectorTests: XCTestCase {
    // Destination: Union Square-ish. Each 0.001° of latitude is ~111 m.
    let destination = Coordinate(latitude: 40.7359, longitude: -73.9911)

    func dock(_ id: String, metersNorth: Double, open: Int, returning: Bool = true, installed: Bool = true) -> Dock {
        Dock(id: id, name: "Dock \(id)",
             coordinate: Coordinate(latitude: destination.latitude + metersNorth / 111_000, longitude: destination.longitude),
             capacity: 30, openDocks: open, bikesAvailable: 30 - open,
             isInstalled: installed, isReturning: returning, lastReported: nil)
    }

    func rider(metersNorth: Double) -> Coordinate {
        Coordinate(latitude: destination.latitude + metersNorth / 111_000, longitude: destination.longitude)
    }

    var selector: DockSelector { DockSelector(preferences: .default) }

    func testInitialPicksClosestOpenDockAndListsCloserFullOnes() {
        let docks = [dock("far", metersNorth: 400, open: 10), dock("near", metersNorth: 100, open: 10), dock("full", metersNorth: 20, open: 0)]
        guard case .initial(let pick, let closerFull) = selector.evaluate(currentTarget: nil, docks: docks, destination: destination, riderLocation: nil) else {
            return XCTFail("expected an initial pick")
        }
        XCTAssertEqual(pick.dock.id, "near")
        XCTAssertEqual(closerFull.map(\.id), ["full"])
    }

    func testClosestDockIsPickedEvenWithOneSpotLeft() {
        let docks = [dock("tight", metersNorth: 100, open: 1), dock("roomy", metersNorth: 150, open: 8)]
        XCTAssertEqual(selector.rankedCandidates(docks: docks, destination: destination).first?.dock.id, "tight")
    }

    func testChecksMoreOftenWhenTargetIsDownToLastSpots() {
        XCTAssertEqual(selector.refreshInterval(target: dock("a", metersNorth: 0, open: 2)), DockSelector.fastRefreshSeconds)
        XCTAssertEqual(selector.refreshInterval(target: dock("a", metersNorth: 0, open: 1)), DockSelector.fastRefreshSeconds)
        XCTAssertEqual(selector.refreshInterval(target: dock("a", metersNorth: 0, open: 3)), DockSelector.normalRefreshSeconds)
        XCTAssertEqual(selector.refreshInterval(target: nil), DockSelector.normalRefreshSeconds)
    }

    func testWatchesOnlyFullDocksCloserThanTarget() {
        let target = dock("target", metersNorth: 200, open: 5)
        let docks = [
            dock("full-close", metersNorth: 50, open: 0),
            dock("not-returning", metersNorth: 70, open: 4, returning: false),
            dock("out-of-service", metersNorth: 60, open: 0, installed: false),
            dock("open-close", metersNorth: 80, open: 3),
            target,
            dock("full-farther", metersNorth: 300, open: 0),
        ]
        XCTAssertEqual(selector.fullDocksCloser(than: target, docks: docks, destination: destination).map(\.id),
                       ["full-close", "not-returning"])
    }

    func testFallsBackBeyondMaxWalkWhenNothingCloser() {
        let docks = [dock("close-but-full", metersNorth: 100, open: 0), dock("far", metersNorth: 900, open: 5)]
        XCTAssertEqual(selector.rankedCandidates(docks: docks, destination: destination).map(\.dock.id), ["far"])
    }

    func testNoDockAvailable() {
        let docks = [dock("a", metersNorth: 100, open: 0), dock("b", metersNorth: 200, open: 3, returning: false)]
        XCTAssertEqual(selector.evaluate(currentTarget: nil, docks: docks, destination: destination, riderLocation: nil), .noDockAvailable)
    }

    func testTargetFillingUpPicksNextClosest() {
        let target = dock("target", metersNorth: 100, open: 4)
        let docks = [dock("target", metersNorth: 100, open: 0), dock("backup", metersNorth: 300, open: 6), dock("backup-far", metersNorth: 450, open: 9)]
        guard case .targetUnavailable(let old, let replacement) = selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil) else {
            return XCTFail("expected target unavailable")
        }
        XCTAssertEqual(old.id, "target")
        XCTAssertEqual(old.openDocks, 0, "should report the fresh status, not the stale snapshot")
        XCTAssertEqual(replacement?.dock.id, "backup")
    }

    func testTargetMissingFromFeedCountsAsUnavailable() {
        let target = dock("gone", metersNorth: 100, open: 4)
        let docks = [dock("backup", metersNorth: 300, open: 6)]
        guard case .targetUnavailable(_, let replacement) = selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil) else {
            return XCTFail("expected target unavailable")
        }
        XCTAssertEqual(replacement?.dock.id, "backup")
    }

    func testMuchCloserDockOpeningIsOffered() {
        let target = dock("target", metersNorth: 400, open: 6)
        let docks = [target, dock("closer", metersNorth: 50, open: 5)]
        guard case .betterDockAvailable(let current, let better, let wasFull) = selector.evaluate(
            currentTarget: target, docks: docks, destination: destination, riderLocation: rider(metersNorth: 2_000)) else {
            return XCTFail("expected a better dock")
        }
        XCTAssertEqual(current.dock.id, "target")
        XCTAssertEqual(better.dock.id, "closer")
        XCTAssertFalse(wasFull)
    }

    func testWatchedFullDockOpeningUpIsAlwaysOffered() {
        // Rerouted away from "primary" when it filled; now someone took a bike and it has a spot.
        let target = dock("backup", metersNorth: 120, open: 6)
        let docks = [dock("primary", metersNorth: 60, open: 1), target]
        guard case .betterDockAvailable(_, let better, let wasFull) = selector.evaluate(
            currentTarget: target, docks: docks, destination: destination, riderLocation: rider(metersNorth: 2_000), watched: ["primary"]) else {
            return XCTFail("a watched dock that opens up should be offered even when it's only a little closer")
        }
        XCTAssertEqual(better.dock.id, "primary")
        XCTAssertTrue(wasFull)
    }

    func testSmallImprovementFromUnwatchedDockIsIgnored() {
        let target = dock("target", metersNorth: 150, open: 6)
        let docks = [target, dock("slightly-closer", metersNorth: 100, open: 6)]
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil), .noChange)
    }

    func testNoSwitchOffersOnceNearlyThere() {
        let target = dock("target", metersNorth: 400, open: 6)
        let docks = [target, dock("closer", metersNorth: 50, open: 5)]
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination,
                                         riderLocation: rider(metersNorth: 450), watched: ["closer"]), .noChange)
    }

    func testFullTargetStillReroutesWhenNearlyThere() {
        let target = dock("target", metersNorth: 400, open: 6)
        let docks = [dock("target", metersNorth: 400, open: 0), dock("backup", metersNorth: 50, open: 5)]
        guard case .targetUnavailable = selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: rider(metersNorth: 410)) else {
            return XCTFail("a full dock must reroute even right next to it")
        }
    }

    func testDeclinedDockIsNotOfferedAgain() {
        let target = dock("target", metersNorth: 400, open: 6)
        let docks = [target, dock("closer", metersNorth: 50, open: 5)]
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil,
                                         declined: ["closer"], watched: ["closer"]), .noChange)
    }

    // MARK: Full docks beyond Max walk

    func testWatchesFullDocksBeyondMaxWalkWhenTargetIsFartherStill() {
        // Nothing open within the 500 m Max walk, so the target is a fallback at 620 m.
        let target = dock("target", metersNorth: 620, open: 5)
        let docks = [dock("full-near", metersNorth: 100, open: 0), dock("full-520", metersNorth: 520, open: 0),
                     target, dock("full-farther", metersNorth: 700, open: 0)]
        XCTAssertEqual(selector.fullDocksCloser(than: target, docks: docks, destination: destination).map(\.id),
                       ["full-near", "full-520"])
    }

    func testDockReroutedAwayFromBeyondMaxWalkIsOfferedWhenItOpens() {
        // The 560 m target fills and the rider is sent to 620 m: under 100 m farther, and both past Max walk.
        let first = dock("first", metersNorth: 560, open: 3)
        var docks = [dock("first", metersNorth: 560, open: 0), dock("second", metersNorth: 620, open: 6)]
        guard case .targetUnavailable(let old, let replacement?) = selector.evaluate(
            currentTarget: first, docks: docks, destination: destination, riderLocation: nil) else {
            return XCTFail("expected a reroute")
        }
        XCTAssertEqual(replacement.dock.id, "second")
        XCTAssertEqual(Announcements.rerouted(to: replacement, from: old, destination: destination),
                       "Rerouting to Dock second. I'll let you know if Dock first opens up.")
        let watched = Set(selector.fullDocksCloser(than: replacement.dock, docks: docks, destination: destination).map(\.id))
        XCTAssertEqual(watched, ["first"], "the dock just rerouted away from must be watched")

        docks[0].openDocks = 1
        guard case .betterDockAvailable(_, let better, let wasFull) = selector.evaluate(
            currentTarget: replacement.dock, docks: docks, destination: destination, riderLocation: nil, watched: watched) else {
            return XCTFail("the watched dock opening up should be offered")
        }
        XCTAssertEqual(better.dock.id, "first")
        XCTAssertTrue(wasFull)
    }

    // MARK: Keeping a full target

    func testKeptFullTargetIsStillOfferedACloserDockThatOpens() {
        // "target" filled and the rider said no to rerouting to "backup".
        let target = dock("target", metersNorth: 300, open: 0)
        let kept = KeptTarget(dockId: "target", riderSaidNo: true)
        var docks = [dock("closer", metersNorth: 100, open: 0), target, dock("backup", metersNorth: 450, open: 6)]
        let watched = Set(selector.fullDocksCloser(than: target, docks: docks, destination: destination).map(\.id))
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil,
                                         declined: ["backup"], watched: watched, kept: kept), .keepingFullTarget,
                       "no asking again about the dock the rider turned down")

        docks[0].openDocks = 2
        // Offered even right next to the full target, since it's no place to arrive at.
        guard case .betterDockAvailable(let current, let better, let wasFull) = selector.evaluate(
            currentTarget: target, docks: docks, destination: destination, riderLocation: rider(metersNorth: 310),
            declined: ["backup"], watched: watched, kept: kept) else {
            return XCTFail("a closer dock opening up should be offered while heading to a full dock")
        }
        XCTAssertEqual(current.dock.id, "target")
        XCTAssertEqual(better.dock.id, "closer")
        XCTAssertTrue(wasFull)
    }

    func testKeptFullTargetIsNotOfferedFartherOrTurnedDownDocks() {
        let target = dock("target", metersNorth: 300, open: 0)
        let docks = [dock("closer-declined", metersNorth: 100, open: 3), target, dock("farther", metersNorth: 400, open: 6)]
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil,
                                         declined: ["closer-declined"], kept: KeptTarget(dockId: "target", riderSaidNo: true)),
                       .keepingFullTarget)
    }

    func testEverythingFullThenADockOpensAsksToRerouteAgain() {
        // Nothing was open when "target" filled; the rider was told they'd hear as soon as one opens.
        let target = dock("target", metersNorth: 100, open: 0)
        let kept = KeptTarget(dockId: "target", riderSaidNo: false)
        var docks = [target, dock("other", metersNorth: 450, open: 0)]
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil, kept: kept),
                       .keepingFullTarget)

        docks[1].openDocks = 1
        guard case .targetUnavailable(let old, let replacement) = selector.evaluate(
            currentTarget: target, docks: docks, destination: destination, riderLocation: nil, kept: kept) else {
            return XCTFail("a dock opening up should bring back the reroute question")
        }
        XCTAssertEqual(old.id, "target")
        XCTAssertEqual(replacement?.dock.id, "other")
    }

    func testKeptTargetWithRoomAgainIsHandledNormally() {
        let target = dock("target", metersNorth: 300, open: 2)
        let docks = [target, dock("backup", metersNorth: 450, open: 6)]
        XCTAssertEqual(selector.evaluate(currentTarget: target, docks: docks, destination: destination, riderLocation: nil,
                                         kept: KeptTarget(dockId: "target", riderSaidNo: true)), .noChange)
    }
}

final class AnnouncementsTests: XCTestCase {
    let destination = Coordinate(latitude: 40.7359, longitude: -73.9911)

    func dock(_ name: String, metersNorth: Double, open: Int) -> Dock {
        Dock(id: name, name: name,
             coordinate: Coordinate(latitude: destination.latitude + metersNorth / 111_000, longitude: destination.longitude),
             capacity: 30, openDocks: open, bikesAvailable: 30 - open,
             isInstalled: true, isReturning: true, lastReported: nil)
    }

    func candidate(_ dock: Dock) -> DockCandidate {
        DockCandidate(dock: dock, walkMeters: dock.coordinate.distance(to: destination))
    }

    func testStartWithClosestDockFull() {
        let primary = dock("W 21 St & 6 Ave", metersNorth: 30, open: 0)
        let next = candidate(dock("W 22 St & 8 Ave", metersNorth: 122, open: 5))
        XCTAssertEqual(
            Announcements.initialPick(next, closerFull: [primary]),
            "West 21 Street and 6 Avenue, the closest dock to your destination, is full. The next closest dock is West 22 Street and 8 Avenue, "
                + "\(SpokenText.distance(next.walkMeters)) from your destination, with 5 spots left. Heading there. "
                + "I'll let you know if West 21 Street and 6 Avenue opens up."
        )
    }

    func testTargetFillsUp() {
        let old = dock("W 21 St & 6 Ave", metersNorth: 30, open: 0)
        let next = candidate(dock("W 22 St & 8 Ave", metersNorth: 122, open: 1))
        let sentence = Announcements.targetFull(old: old, replacement: next)
        XCTAssertTrue(sentence.hasPrefix("West 21 Street and 6 Avenue is now full. The next closest dock is West 22 Street and 8 Avenue,"))
        XCTAssertTrue(sentence.contains("with 1 spot left."))
        XCTAssertTrue(sentence.hasSuffix("I'll reroute you there unless you say no."))
        XCTAssertEqual(Announcements.rerouted(to: next, from: old, destination: destination),
                       "Rerouting to West 22 Street and 8 Avenue. I'll let you know if West 21 Street and 6 Avenue opens up.")
    }

    func testWatchedDockOpensUp() {
        let current = candidate(dock("W 22 St & 8 Ave", metersNorth: 122, open: 5))
        let reopened = candidate(dock("W 21 St & 6 Ave", metersNorth: 30, open: 1))
        let sentence = Announcements.closerDockOpened(reopened, current: current, wasFull: true)
        XCTAssertTrue(sentence.hasPrefix("West 21 Street and 6 Avenue just opened up, with 1 spot left."))
        XCTAssertTrue(sentence.hasSuffix("Want to switch? Say yes or no."))
    }

    func testDockOpensWhileHeadingToAFullDock() {
        let old = dock("W 21 St & 6 Ave", metersNorth: 30, open: 0)
        let next = candidate(dock("W 22 St & 8 Ave", metersNorth: 122, open: 1))
        XCTAssertEqual(Announcements.dockOpened(next, whileFull: old),
                       "West 22 Street and 8 Avenue just opened up, \(SpokenText.distance(next.walkMeters)) from your destination, "
                        + "with 1 spot left. West 21 Street and 6 Avenue is still full, so I'll reroute you there unless you say no.")
    }

    func testTargetMissingFromFeedIsNotCalledAlmostFull() {
        // The target dropped out of the feed; its last snapshot still says it had spots.
        let gone = dock("W 21 St & 6 Ave", metersNorth: 30, open: 4)
        let docks = [dock("W 22 St & 8 Ave", metersNorth: 122, open: 5)]
        guard case .targetUnavailable(let old, let replacement?) = DockSelector(preferences: .default).evaluate(
            currentTarget: gone, docks: docks, destination: destination, riderLocation: nil) else {
            return XCTFail("expected a reroute")
        }
        let reporting = docks.contains { $0.id == old.id } // as RideSession works it out
        XCTAssertFalse(reporting)
        let question = Announcements.targetFull(old: old, replacement: replacement, reporting: reporting)
        XCTAssertTrue(question.hasPrefix("West 21 Street and 6 Avenue isn't reporting right now. The next closest dock is West 22 Street and 8 Avenue,"))
        XCTAssertFalse(question.contains("almost full"))
        XCTAssertFalse(Announcements.dockOpened(replacement, whileFull: old, reporting: reporting).contains("almost full"))
        XCTAssertFalse(Announcements.everythingFull(old: old, reporting: reporting).contains("almost full"))
        // It can't be watched, so there's no promise to say when it opens up.
        XCTAssertEqual(Announcements.rerouted(to: replacement, from: old, destination: destination, reporting: reporting),
                       "Rerouting to West 22 Street and 8 Avenue.")
    }

    func testNoWatchPromiseForOutOfServiceDock() {
        var old = dock("W 21 St & 6 Ave", metersNorth: 30, open: 0)
        old.isInstalled = false
        let next = candidate(dock("W 22 St & 8 Ave", metersNorth: 122, open: 5))
        XCTAssertEqual(Announcements.rerouted(to: next, from: old, destination: destination), "Rerouting to West 22 Street and 8 Avenue.")
    }

    func testFeedOutOfReachWording() {
        let target = dock("W 21 St & 6 Ave", metersNorth: 30, open: 3)
        XCTAssertEqual(Announcements.feedUnreachable(target: target, hasOldCounts: true),
                       "I can't reach Citi Bike right now, so I can't tell if West 21 Street and 6 Avenue fills up. I'll keep trying.")
        XCTAssertEqual(Announcements.feedUnreachable(target: nil, hasOldCounts: true),
                       "I can't reach Citi Bike right now, so dock counts may be out of date. I'll keep trying.")
        XCTAssertEqual(Announcements.feedUnreachable(target: nil, hasOldCounts: false),
                       "I can't reach Citi Bike right now, so I can't pick a dock yet. I'll keep trying.")
    }

    func testHeadsUpWhenTargetGetsLow() {
        let target = dock("Bleecker St & Crosby St", metersNorth: 50, open: 2)
        XCTAssertEqual(Announcements.spotsChanged(target, from: 6, lowThreshold: 2),
                       "Heads up, Bleecker Street and Crosby Street is down to 2 spots. I'm checking it more often now.")
        let lastSpot = dock("Bleecker St & Crosby St", metersNorth: 50, open: 1)
        XCTAssertEqual(Announcements.spotsChanged(lastSpot, from: 2, lowThreshold: 2),
                       "Heads up, Bleecker Street and Crosby Street is down to its last spot.")
        XCTAssertNil(Announcements.spotsChanged(dock("x", metersNorth: 0, open: 7), from: 6, lowThreshold: 2))
    }
}

final class FeedFreshnessTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)

    func testOutOfReachIsSaidOnceAndRecoveryOnce() {
        var freshness = FeedFreshness()
        XCTAssertNil(freshness.update(lastUpdate: start, now: start))
        XCTAssertNil(freshness.update(lastUpdate: start, now: start.addingTimeInterval(90)), "a missed check or two is fine")
        XCTAssertEqual(freshness.update(lastUpdate: start, now: start.addingTimeInterval(121)), .wentStale)
        XCTAssertTrue(freshness.isStale)
        XCTAssertNil(freshness.update(lastUpdate: start, now: start.addingTimeInterval(300)), "said once, not on every check")
        XCTAssertTrue(freshness.isStale)

        let back = start.addingTimeInterval(330)
        XCTAssertEqual(freshness.update(lastUpdate: back, now: back), .cameBack)
        XCTAssertFalse(freshness.isStale)
        XCTAssertNil(freshness.update(lastUpdate: back, now: back.addingTimeInterval(30)))
    }

    func testNoFeedAtAllCountsAsOutOfReach() {
        var freshness = FeedFreshness()
        XCTAssertEqual(freshness.update(lastUpdate: nil, now: start), .wentStale)
    }
}

final class GBFSDecodingTests: XCTestCase {
    func testDecodesCitiBikeIntegerBooleans() throws {
        // Shape copied from the live Citi Bike station_status feed.
        let json = """
        {"data":{"stations":[{"station_id":"7a6fc75f-a605-4dd6-b567-b2bbbfb862f3","num_bikes_available":3,"num_bikes_disabled":0,
        "num_docks_available":12,"num_docks_disabled":0,"is_installed":1,"is_renting":1,"is_returning":0,"last_reported":1759800000,
        "legacy_id":"4871","num_ebikes_available":1,"eightd_has_available_keys":false}]},"last_updated":1759800010,"ttl":5,"version":"2.3"}
        """
        let feed = try JSONDecoder().decode(GBFSFeed<GBFSStationList<StationStatus>>.self, from: Data(json.utf8))
        let station = try XCTUnwrap(feed.data.stations.first)
        XCTAssertEqual(station.numDocksAvailable, 12)
        XCTAssertEqual(station.numDocksDisabled, 0)
        XCTAssertEqual(station.numEbikesAvailable, 1)
        XCTAssertTrue(station.isInstalled)
        XCTAssertFalse(station.isReturning)
        XCTAssertEqual(feed.ttl, 5)
    }

    func testDecodesSpecBooleansAndInformation() throws {
        let status = """
        {"data":{"stations":[{"station_id":"a","num_bikes_available":1,"num_docks_available":2,"is_installed":true,"is_renting":true,"is_returning":true,"last_reported":1}]}}
        """
        let info = """
        {"data":{"stations":[{"station_id":"a","name":"W 21 St & 6 Ave","lat":40.7417,"lon":-73.9942,"capacity":55},
        {"station_id":"b","name":"No status","lat":40.7,"lon":-73.9}]}}
        """
        let s = try JSONDecoder().decode(GBFSFeed<GBFSStationList<StationStatus>>.self, from: Data(status.utf8))
        let i = try JSONDecoder().decode(GBFSFeed<GBFSStationList<StationInformation>>.self, from: Data(info.utf8))
        let docks = Dock.merge(information: i.data.stations, status: s.data.stations)
        XCTAssertEqual(docks.count, 1, "stations without status are dropped")
        XCTAssertEqual(docks.first?.name, "W 21 St & 6 Ave")
        XCTAssertEqual(docks.first?.capacity, 55)
        XCTAssertTrue(docks.first?.acceptsReturns == true)
        XCTAssertNil(docks.first?.disabledDocks, "a feed without a broken-dock count says nothing about it")
    }
}

final class SpokenTextTests: XCTestCase {
    func testStationNamesReadNaturally() {
        XCTAssertEqual(SpokenText.stationName("W 21 St & 6 Ave"), "West 21 Street and 6 Avenue")
        XCTAssertEqual(SpokenText.stationName("St Marks Pl & 1 Ave"), "Saint Marks Place and 1 Avenue")
        XCTAssertEqual(SpokenText.stationName("E 7 St & Ave A"), "East 7 Street and Avenue A")
        XCTAssertEqual(SpokenText.stationName("Bleecker St & Crosby St"), "Bleecker Street and Crosby Street")
    }

    func testDistances() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual(SpokenText.distance(100, locale: us), "350 feet")
        XCTAssertEqual(SpokenText.distance(1_609, locale: us), "1 mile")
        XCTAssertEqual(SpokenText.distance(2_500, locale: us), "1.6 miles")
        XCTAssertEqual(SpokenText.distance(420, locale: Locale(identifier: "en_GB")), "400 meters")
    }

    func testVoiceAnswers() {
        XCTAssertEqual(VoiceAnswerParser.parse("Yes"), .yes)
        XCTAssertEqual(VoiceAnswerParser.parse("yeah switch"), .yes)
        XCTAssertEqual(VoiceAnswerParser.parse("No thanks"), .no)
        // Mixed answers used to go by the last word. Now they're ambiguous, so neither is acted on
        // (the buttons and the default still apply), which keeps stray audio from deciding.
        XCTAssertNil(VoiceAnswerParser.parse("no wait yes"))
        XCTAssertEqual(VoiceAnswerParser.parse("Don't"), .no)
        XCTAssertNil(VoiceAnswerParser.parse("what was that"))
    }
}
