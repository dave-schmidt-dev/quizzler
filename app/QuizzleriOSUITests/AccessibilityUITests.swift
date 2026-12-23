import XCTest
import UIKit

@MainActor
final class AccessibilityUITests: XCTestCase {
    private let timeout: TimeInterval = 5

    private func fixture() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_FIXTURE"] = "enabled"
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launch()
        XCTAssertTrue(app.otherElements["fixture-root"].waitForExistence(timeout: timeout))
        return app
    }

    /// C14: the Learn row hides while the hero offers learning, so a test that
    /// wants the learn session taps whichever surface Today shows. The row is
    /// preferred when present, because there the hero starts a due review.
    private func startLearnSession(_ app: XCUIApplication) {
        let learnNew = app.buttons["today-learn-new"]
        if learnNew.waitForExistence(timeout: timeout) {
            learnNew.tap()
        } else {
            let heroStart = app.buttons["today-hero-start"]
            XCTAssertTrue(heroStart.waitForExistence(timeout: timeout),
                          "Today shows neither the Learn row nor the learning hero")
            heroStart.tap()
        }
    }

    func testProgressAndSettingsNavigationExposeAccessibleControls() {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launch()

        // C12: Progress must start the same work Today does, so seed one
        // missed answer before switching tabs. Blind answers cannot force a
        // miss, so answer until the verdict reports one; a question with no
        // blind answer path is skipped, which records nothing.
        startLearnSession(app)

        var seededMiss = false
        for _ in 0..<20 {
            if app.staticTexts["session-complete-heading"].exists { break }
            let choice = app.buttons["question-choice-0"]
            if choice.waitForExistence(timeout: timeout) {
                choice.tap()
                let checkAnswer = app.buttons["Check Answer"]
                if checkAnswer.exists {
                    XCTAssertTrue(checkAnswer.isEnabled, "an answer was selected but Check Answer stayed disabled")
                    checkAnswer.tap()
                }
                let verdict = app.descendants(matching: .any)["question-verdict"]
                XCTAssertTrue(verdict.waitForExistence(timeout: timeout), "answering produced no verdict")
                if verdict.label == "Incorrect" {
                    seededMiss = true
                    break
                }
                let next = app.buttons["Next question"]
                let finish = app.buttons["Finish session"]
                XCTAssertTrue(next.exists || finish.exists, "feedback offered no way forward")
                if next.exists {
                    next.tap()
                } else {
                    finish.tap()
                }
            } else {
                let skip = app.buttons["question-skip"]
                XCTAssertTrue(skip.waitForExistence(timeout: timeout), "the session serves a question with neither a blind answer path nor a skip")
                skip.tap()
            }
        }
        XCTAssertTrue(seededMiss, "a full blind session produced no missed question, so Progress's retry action cannot be exercised")

        let exitSeededSession = app.buttons["session-end"]
        XCTAssertTrue(exitSeededSession.waitForExistence(timeout: timeout))
        exitSeededSession.tap()
        XCTAssertTrue(app.buttons["today-hero-start"].waitForExistence(timeout: timeout), "ending the session did not return to Today")

        let progress = app.buttons["Progress"]
        XCTAssertTrue(progress.waitForExistence(timeout: timeout))
        XCTAssertTrue(progress.isHittable, "Progress tab must be tappable without scrolling")
        progress.tap()
        XCTAssertFalse(app.navigationBars["Progress"].isHittable, "Progress has a redundant system navigation bar")
        XCTAssertTrue(app.descendants(matching: .any)["progress-coverage"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.descendants(matching: .any)["global-progress-status"].exists, "Progress lost the global sync status")

        // C12: tapping Missed starts the same retry session Today's row starts.
        let retryMissed = app.buttons["progress-retry-missed"]
        XCTAssertTrue(retryMissed.waitForExistence(timeout: timeout), "Progress exposes no retry action for missed questions")
        XCTAssertTrue(retryMissed.isHittable, "Progress retry action is not tappable without scrolling")
        retryMissed.tap()
        XCTAssertTrue(app.descendants(matching: .any)["question-shell"].waitForExistence(timeout: timeout), "tapping Missed on Progress started no retry session")

        let exitRetrySession = app.buttons["session-end"]
        XCTAssertTrue(exitRetrySession.waitForExistence(timeout: timeout))
        exitRetrySession.tap()
        XCTAssertTrue(app.buttons["today-hero-start"].waitForExistence(timeout: timeout), "ending the retry session did not return to Today")

        let settings = app.buttons["Settings"]
        XCTAssertTrue(settings.waitForExistence(timeout: timeout))
        XCTAssertTrue(settings.isHittable, "Settings must be tappable without scrolling")
        settings.tap()
        XCTAssertFalse(app.navigationBars["Settings"].isHittable, "Settings has a redundant system navigation bar")
        XCTAssertFalse(app.descendants(matching: .any)["settings-progress-status"].exists, "Settings repeats the shared sync badge")
        XCTAssertTrue(app.descendants(matching: .any)["global-progress-status"].exists, "Settings lost the global sync status")

        let defaultLimit = app.descendants(matching: .any)["settings-default-session-limit"]
        XCTAssertTrue(defaultLimit.waitForExistence(timeout: timeout), "Session length is not reachable from Settings")
        XCTAssertTrue(defaultLimit.isHittable, "Session length is not tappable")

        let scheduledReview = app.switches["settings-scheduled-review"]
        XCTAssertTrue(scheduledReview.waitForExistence(timeout: timeout), "Scheduled review switch is not reachable from Settings")
        XCTAssertTrue(scheduledReview.isHittable, "Scheduled review switch is not tappable")

        let maximumLevel = app.descendants(matching: .any)["settings-maximum-leitner-level"]
        XCTAssertTrue(maximumLevel.waitForExistence(timeout: timeout), "Maximum Leitner level picker is missing")
        XCTAssertTrue(maximumLevel.isHittable, "Maximum Leitner level picker is not reachable")
        let pickerValue = (maximumLevel.value as? String).flatMap { $0.isEmpty ? nil : $0 }
        let pickerDescription = pickerValue ?? maximumLevel.label
        XCTAssertTrue(
            pickerDescription.localizedCaseInsensitiveContains("5"),
            "The picker does not expose the current synced level: \(maximumLevel.debugDescription)"
        )

        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: "global-progress-status").count,
            1,
            "Settings must show exactly one shared sync indicator"
        )

        // C14: the header is Settings' only version surface; About no longer
        // repeats it.
        let versionValue = app.staticTexts["settings-app-version"]
        XCTAssertTrue(versionValue.waitForExistence(timeout: timeout), "Settings did not display the app version in its header")
        XCTAssertTrue(
            versionValue.label.range(of: #"^Quizzler \d+\.\d+\.\d+ \(\d+\)$"#, options: .regularExpression) != nil,
            "Settings version is not a version/build pair: \(versionValue.label)"
        )
        XCTAssertEqual(
            app.descendants(matching: .any).matching(identifier: "settings-app-version").count,
            1,
            "Settings must show the version exactly once"
        )
    }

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

    func testFixtureSurvivesRotationOnEachSupportedDeviceClass() {
        let app = fixture()
        let idiom = UIDevice.current.userInterfaceIdiom
        XCTAssertTrue(idiom == .phone || idiom == .pad, "Unexpected UI test device class: \(idiom)")
        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.otherElements["fixture-root"].waitForExistence(timeout: timeout))
        XCTAssertTrue(app.staticTexts["Today"].exists)
        XCUIDevice.shared.orientation = .portrait
        XCTAssertTrue(app.staticTexts["Today"].waitForExistence(timeout: timeout))
    }
}
