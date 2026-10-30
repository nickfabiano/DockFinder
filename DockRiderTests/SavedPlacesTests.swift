import XCTest
@testable import DockRider

final class SavedPlacesTests: XCTestCase {
    let unionSquare = Destination(name: "Union Square Park", coordinate: Coordinate(latitude: 40.7359, longitude: -73.9911))
    let office = Destination(name: "350 5th Ave", coordinate: Coordinate(latitude: 40.7484, longitude: -73.9857))
    let gym = Destination(name: "Equinox", coordinate: Coordinate(latitude: 40.7420, longitude: -74.0048))

    func place(_ name: String, metersNorth: Double) -> Destination {
        Destination(name: name, coordinate: Coordinate(latitude: 40.70 + metersNorth / 111_000, longitude: -73.99))
    }

    func testRecentsAreNewestFirstWithoutRepeats() {
        var places = SavedPlaces()
        places.noteVisited(unionSquare)
        places.noteVisited(office)
        // The same spot under another name, as a different search might return it, moves up instead of repeating.
        places.noteVisited(Destination(name: "Union Sq", coordinate: Coordinate(latitude: 40.7360, longitude: -73.9911)))
        XCTAssertEqual(places.unsavedRecents.map(\.name), ["Union Sq", "350 5th Ave"])
    }

    func testOnlyTheLatestRecentsAreKeptAndShown() {
        var places = SavedPlaces()
        for i in 0..<15 { places.noteVisited(place("P\(i)", metersNorth: Double(i) * 500)) }
        XCTAssertEqual(places.recents.count, SavedPlaces.keptRecents)
        XCTAssertEqual(places.unsavedRecents.map(\.name), ["P14", "P13", "P12", "P11", "P10"])
    }

    func testSavedPlacesAreLeftOutOfRecents() {
        var places = SavedPlaces()
        places.noteVisited(unionSquare)
        places.noteVisited(office)
        places.noteVisited(gym)
        places.save(office, as: .work)
        places.save(gym, as: .favorite)
        XCTAssertEqual(places.unsavedRecents, [unionSquare])
    }

    func testSavingAsHomeReplacesTheOldHome() {
        var places = SavedPlaces()
        places.save(unionSquare, as: .home)
        places.save(gym, as: .home)
        XCTAssertEqual(places.home, gym)
        XCTAssertNil(places.slot(of: unionSquare))
    }

    func testAPlaceIsSavedInOneSlotOnly() {
        var places = SavedPlaces()
        places.save(office, as: .favorite)
        places.save(office, as: .work)
        XCTAssertEqual(places.slot(of: office), .work)
        XCTAssertTrue(places.favorites.isEmpty)

        places.save(office, as: .home)
        XCTAssertEqual(places.slot(of: office), .home)
        XCTAssertNil(places.work)

        places.save(gym, as: .favorite)
        places.save(gym, as: .favorite)
        XCTAssertEqual(places.favorites, [gym], "saving a favorite twice keeps one")
    }

    func testRemovingKeepsItInRecents() {
        var places = SavedPlaces()
        places.noteVisited(unionSquare)
        places.save(unionSquare, as: .home)
        XCTAssertTrue(places.unsavedRecents.isEmpty)
        places.remove(unionSquare)
        XCTAssertNil(places.home)
        XCTAssertEqual(places.unsavedRecents, [unionSquare])
        places.clearRecents()
        XCTAssertTrue(places.recents.isEmpty)
    }

    func testSurvivesSavingAndLoading() throws {
        var places = SavedPlaces()
        places.save(unionSquare, as: .home)
        places.save(office, as: .work)
        places.save(gym, as: .favorite)
        places.noteVisited(place("Somewhere", metersNorth: 0))
        let loaded = try JSONDecoder().decode(SavedPlaces.self, from: JSONEncoder().encode(places))
        XCTAssertEqual(loaded, places)
    }
}
