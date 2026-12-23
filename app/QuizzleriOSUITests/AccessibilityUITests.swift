import XCTest

@MainActor
final class AccessibilityUITests: XCTestCase {
    private let timeout: TimeInterval = 5

    func testSettingsMaximumLevelReductionRequiresConfirmation() {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launch()

        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        settings.tap()
        let maximumLevel = app.descendants(matching: .any)["settings-maximum-leitner-level"]
        XCTAssertTrue(maximumLevel.waitForExistence(timeout: timeout), "Maximum Leitner level picker is missing")

        maximumLevel.tap()
        let lowerLevel = app.buttons["Level 3 · 7 days"]
        XCTAssertTrue(lowerLevel.waitForExistence(timeout: timeout), "The maximum level picker offers no lower level")
        lowerLevel.tap()

        let confirmation = app.alerts.firstMatch
        XCTAssertTrue(
            confirmation.waitForExistence(timeout: timeout),
            "Lowering the maximum level was applied without a confirmation"
        )
        XCTAssertTrue(confirmation.buttons["Cancel"].exists, "The confirmation cannot be cancelled")
        XCTAssertTrue(
            confirmation.buttons["Lower to level 3"].exists,
            "The confirmation does not name the level it would apply"
        )

        confirmation.buttons["Cancel"].tap()

        let pickerValue = (maximumLevel.value as? String).flatMap { $0.isEmpty ? nil : $0 }
        let pickerDescription = pickerValue ?? maximumLevel.label
        XCTAssertTrue(
            pickerDescription.localizedCaseInsensitiveContains("5"),
            "Cancelling the confirmation still changed the maximum level: \(maximumLevel.debugDescription)"
        )
        XCTAssertFalse(app.alerts.firstMatch.exists, "The confirmation stayed on screen after cancelling")
        XCTAssertFalse(
            app.descendants(matching: .any)["settings-maximum-leitner-error"].exists,
            "Cancelling the confirmation reported a failure"
        )
    }

    func testYourCoursesEdgeSwipeReturnsToToday() {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launch()

        let courseControl = app.buttons["today-change-course"]
        XCTAssertTrue(courseControl.waitForExistence(timeout: timeout), "Today header course control is missing")
        courseControl.tap()
        XCTAssertTrue(app.staticTexts["courses-heading"].waitForExistence(timeout: timeout), "Course control did not navigate to Your courses")

        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.005, dy: 0.5))
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)))
        XCTAssertTrue(app.buttons["today-change-course"].waitForExistence(timeout: timeout), "Edge swipe did not return to Today")
        XCTAssertFalse(app.buttons["courses-back-to-today"].exists, "Your courses remained after the edge swipe")
    }
}
