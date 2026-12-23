import XCTest
import Foundation

/// Drives Today's one-time session length through the real Launchpad. Today's
/// menu opens only on a real touch, so this one stays a milestone journey; the
/// other preferences are covered in HostedPreferencesTests. Every launch uses the offline fixtures plus the synthetic pack,
/// so served counts and Today's offer are deterministic rather than whatever
/// this build happens to bundle, and every launch resets the device-local
/// study preferences so no test inherits or leaks a Settings default.
@MainActor
final class StudyPreferencesUITests: XCTestCase {
    let timeout: TimeInterval = 5

    private func launchApp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launchEnvironment["QUIZZLER_UI_TEST_RESET_PREFERENCES"] = "enabled"
        app.launchEnvironment["QUIZZLER_UI_TEST_SYNTHETIC_PACK"] = "45"
        app.launch()
        return app
    }

    override func tearDown() {
        // A test's preferences must not leak into any later launch on this
        // simulator: relaunch once with the reset environment, then terminate.
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launchEnvironment["QUIZZLER_UI_TEST_RESET_PREFERENCES"] = "enabled"
        app.launch()
        app.terminate()
        super.tearDown()
    }

    func testTodayOneTimeOverrideIsConsumedOnlyByAValidStart() throws {
        let app = launchApp()
        waitForToday(app)

        let menu = app.descendants(matching: .any)["today-session-length"]
        assertValue("Up to 10 questions", on: menu,
                    message: "Today did not start from the Settings default")
        choose("20 questions", from: menu, in: app)
        assertValue("Up to 20 questions", on: menu,
                    message: "Today did not adopt the one-time choice")

        startSession(app)
        XCTAssertEqual(try servedBatchSize(app), 20,
                       "the one-time choice did not size the session it started")
        endSession(app)

        assertValue("Up to 10 questions", on: menu,
                    message: "the one-time choice outlived the session it sized")
        openSettings(app)
        assertLabelContains("10 questions",
                            on: app.buttons["settings-default-session-limit"],
                            message: "the one-time choice rewrote the Settings default")
    }

    // MARK: - Launchpad helpers

    private func waitForToday(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["today-hero-start"].waitForExistence(timeout: timeout),
                      "Today never became ready; progress or the synthetic pack never loaded")
    }

    private func openSettings(_ app: XCUIApplication) {
        app.buttons["Settings"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["settings-default-session-limit"]
            .waitForExistence(timeout: timeout), "Settings never appeared")
    }

    /// The hero always starts a session; the Learn row appears only while the
    /// hero offers due reviews, so tap whichever surface Today shows.
    private func startSession(_ app: XCUIApplication) {
        let hero = app.buttons["today-hero-start"]
        XCTAssertTrue(hero.waitForExistence(timeout: timeout), "Today shows no session start")
        let learnNew = app.buttons["today-learn-new"]
        (learnNew.exists ? learnNew : hero).tap()
        XCTAssertTrue(app.buttons["question-report"].waitForExistence(timeout: timeout),
                      "starting a session never opened a question")
    }

    private func endSession(_ app: XCUIApplication) {
        let end = app.buttons["session-end"]
        XCTAssertTrue(end.waitForExistence(timeout: timeout),
                      "the session header exposes no end control")
        end.tap()
        waitForToday(app)
    }

    /// The pinned header captions a session "Question N of M in this session";
    /// M is the served batch size.
    private func servedBatchSize(_ app: XCUIApplication) throws -> Int {
        let position = app.staticTexts["session-position"]
        XCTAssertTrue(position.waitForExistence(timeout: timeout),
                      "the session header shows no position")
        return try integers(in: position.label,
                            matching: #"^Question (\d+) of (\d+) in this session$"#)[1]
    }

    /// Opens a picker or menu and taps the option with exactly this label.
    private func choose(_ option: String, from control: XCUIElement, in app: XCUIApplication) {
        XCTAssertTrue(control.waitForExistence(timeout: timeout), "the choice control never appeared")
        control.tap()
        let choice = app.buttons[option]
        XCTAssertTrue(choice.waitForExistence(timeout: timeout), "no \(option) option was offered")
        choice.tap()
    }

    private func assertValue(_ expected: String, on element: XCUIElement, message: String) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", expected),
            object: element
        )
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, message)
    }

    /// A Settings menu picker reports its selection in its label
    /// ("Session length, 10 questions"), not in its value.
    private func assertLabelContains(_ fragment: String, on element: XCUIElement, message: String) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", fragment),
            object: element
        )
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed, message)
    }

    private func integers(in text: String, matching pattern: String) throws -> [Int] {
        let regex = try NSRegularExpression(pattern: pattern)
        let whole = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: whole), match.numberOfRanges > 1 else {
            throw UnreadableLabel(text: text, pattern: pattern)
        }
        return try (1..<match.numberOfRanges).map { group in
            guard let range = Range(match.range(at: group), in: text), let value = Int(text[range]) else {
                throw UnreadableLabel(text: text, pattern: pattern)
            }
            return value
        }
    }

    private struct UnreadableLabel: Error, CustomStringConvertible {
        let text: String
        let pattern: String
        var description: String { "label \(text.debugDescription) does not match \(pattern)" }
    }
}
