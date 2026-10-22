import XCTest
@testable import DockRider

final class PlanDockStatusTests: XCTestCase {
    let destination = Coordinate(latitude: 40.7359, longitude: -73.9911)

    func dock(metersNorth: Double, open: Int) -> Dock {
        Dock(id: "d\(Int(metersNorth))", name: "Dock",
             coordinate: Coordinate(latitude: destination.latitude + metersNorth / 111_000, longitude: destination.longitude),
             capacity: 30, openDocks: open, bikesAvailable: 30 - open,
             isInstalled: true, isReturning: true, lastReported: nil)
    }

    func status(candidates: [DockCandidate], hasFeed: Bool = true, isLoading: Bool = false, failed: Bool = false) -> PlanDockStatus? {
        PlanDockStatus.current(hasCandidates: !candidates.isEmpty, hasFeed: hasFeed, isLoading: isLoading, lastCheckFailed: failed)
    }

    func testLoadingUntilTheFirstCheckFinishes() {
        XCTAssertEqual(status(candidates: [], hasFeed: false, isLoading: true), .loading)
    }

    func testListedDocksNeedNoStatus() {
        let candidates = DockSelector(preferences: .default).rankedCandidates(docks: [dock(metersNorth: 200, open: 5)], destination: destination)
        XCTAssertNil(status(candidates: candidates))
    }

    /// This used to say "Loading live dock status…" forever.
    func testLoadedFeedWithNoDockInRangeSaysSo() {
        // Just past the fallback radius, so the selector has nothing to offer.
        let far = dock(metersNorth: DockSelector.fallbackRadiusMeters + 100, open: 10)
        let full = dock(metersNorth: 100, open: 0)
        let candidates = DockSelector(preferences: .default).rankedCandidates(docks: [far, full], destination: destination)
        XCTAssertEqual(status(candidates: candidates), .noDocksNearby)
        XCTAssertEqual(PlanDockStatus.noDocksNearby.message(locale: Locale(identifier: "en_US")),
                       "No open Citi Bike docks within 1.2 miles of this place.")
        XCTAssertFalse(PlanDockStatus.noDocksNearby.offersRetry)
    }

    func testFailedCheckOffersARetryInsteadOfClaimingOneIsRunning() {
        let unreachable = status(candidates: [], hasFeed: false, failed: true)
        XCTAssertEqual(unreachable, .unreachable(showingOldCounts: false))
        XCTAssertEqual(unreachable?.offersRetry, true)
        XCTAssertFalse(unreachable?.message().contains("Retrying") ?? true)
    }

    func testFailedCheckWithEarlierCountsSaysTheyMayBeOld() {
        let candidates = DockSelector(preferences: .default).rankedCandidates(docks: [dock(metersNorth: 200, open: 5)], destination: destination)
        XCTAssertEqual(status(candidates: candidates, failed: true), .unreachable(showingOldCounts: true))
    }

    func testRetryInFlightShowsLoadingNotTheOldError() {
        XCTAssertEqual(status(candidates: [], hasFeed: false, isLoading: true, failed: true), .loading)
        let candidates = DockSelector(preferences: .default).rankedCandidates(docks: [dock(metersNorth: 200, open: 5)], destination: destination)
        XCTAssertNil(status(candidates: candidates, isLoading: true, failed: true))
    }

    func testNoStatusTextLooksLikeADockRow() {
        // The UI test finds dock rows by "<N> open"; status lines must never match that.
        let all: [PlanDockStatus] = [.loading, .noDocksNearby, .unreachable(showingOldCounts: false), .unreachable(showingOldCounts: true)]
        for locale in [Locale(identifier: "en_US"), Locale(identifier: "en_GB")] {
            for each in all {
                let text = each.message(locale: locale)
                XCTAssertNil(text.range(of: "[0-9]+ open", options: .regularExpression), text)
            }
        }
    }
}
