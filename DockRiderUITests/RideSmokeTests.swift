import XCTest

/// Drives the real app in the simulator: search a destination, see live docks, start a ride,
/// get a target dock, end the ride. Needs network (Apple search + Citi Bike feed).
final class RideSmokeTests: XCTestCase {
    private let app = XCUIApplication()
    private let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    override func setUp() {
        continueAfterFailure = false
    }

    func testSearchStartAndEndRide() {
        app.launch()
        allowSystemAlerts(for: 5)

        let search = app.searchFields["Where are you riding to?"]
        if !search.waitForExistence(timeout: 10) {
            // The search field sits in the navigation bar and can need a pull-down to appear.
            app.swipeDown()
        }
        XCTAssertTrue(search.waitForExistence(timeout: 10), "search field should be visible")
        search.tap()
        search.typeText("Union Square Park")

        let result = app.buttons.containing(NSPredicate(format: "label CONTAINS[c] %@", "Union Square")).firstMatch
        XCTAssertTrue(result.waitForExistence(timeout: 20), "Apple search should suggest Union Square")
        result.tap()

        let docksHeader = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "Docks near")).firstMatch
        XCTAssertTrue(docksHeader.waitForExistence(timeout: 20), "dock list should appear for the destination")
        // List rows can merge their texts into one element, so match any element mentioning "N open".
        let openRow = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", ".*\\b[0-9]+ open\\b.*")).firstMatch
        let loaded = openRow.waitForExistence(timeout: 30)
        if !loaded { dumpScreen() }
        XCTAssertTrue(loaded, "live dock counts should load")

        // Save the destination as Home; a one-tap Home shortcut should appear above the list.
        // The list is still sliding into place after the search closes, so wait for the row to settle.
        // Then tap near its start, on the star and words: the row's middle can fall outside the menu.
        // Tap again if the menu doesn't open.
        let saveRow = app.buttons["Save this place"].firstMatch
        let setHome = app.buttons["Set as Home"]
        XCTAssertTrue(saveRow.waitForExistence(timeout: 5), "the destination should offer Save this place")
        let settled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == true"), object: saveRow)
        _ = XCTWaiter.wait(for: [settled], timeout: 5)
        for _ in 0..<2 where !setHome.exists {
            saveRow.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
            _ = setHome.waitForExistence(timeout: 5)
        }
        let menuOpened = setHome.exists
        if !menuOpened { dumpScreen() }
        XCTAssertTrue(menuOpened, "the save menu should offer Set as Home")
        setHome.tap()
        XCTAssertTrue(app.buttons["Home"].waitForExistence(timeout: 5), "a Home shortcut should appear")
        XCTAssertTrue(app.buttons["Saved as Home"].exists, "the destination should show it's saved as Home")

        app.buttons["Start ride"].tap()

        // Starting a ride asks for speech, microphone and notification permission.
        let headingTo = app.staticTexts["Heading to"]
        let deadline = Date().addingTimeInterval(45)
        while !headingTo.exists, Date() < deadline {
            allowSystemAlerts(for: 2)
        }
        if !headingTo.exists { dumpScreen() }
        XCTAssertTrue(headingTo.exists, "a target dock should be chosen")
        XCTAssertTrue(app.staticTexts["open docks"].exists, "the open-dock count should show")

        app.buttons["End ride"].tap()
        XCTAssertTrue(app.buttons["Start ride"].waitForExistence(timeout: 10), "ending the ride should return to planning")
        XCTAssertEqual(app.state, .runningForeground, "the app should still be running")
    }

    /// Prints what's on screen, line by line, so a CI failure shows why.
    private func dumpScreen() {
        app.debugDescription.split(separator: "\n").forEach { print("UI| \($0)") }
    }

    /// Taps through any permission prompts that appear within `seconds`.
    private func allowSystemAlerts(for seconds: TimeInterval) {
        let deadline = Date().addingTimeInterval(seconds)
        repeat {
            let alert = springboard.alerts.firstMatch
            if alert.waitForExistence(timeout: 1) {
                for label in ["Allow While Using App", "Allow", "OK"] where alert.buttons[label].exists {
                    alert.buttons[label].tap()
                    break
                }
            }
        } while Date() < deadline
    }
}
