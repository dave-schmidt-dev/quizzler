import XCTest
import Foundation

@MainActor
final class QuizWorkflowUITests: XCTestCase {
    let timeout: TimeInterval = 5

    /// C4: number keys pick options and S skips, so a session runs without a
    /// pointer. Return and Escape are bound too, but XCUITest's `typeKey` does
    /// not deliver them to SwiftUI shortcuts in the iOS simulator (probed
    /// 2026-10-05), so they are covered by TASKS.md, not here.
    func testKeyboardShortcutsSkipAndAnswerAQuestion() throws {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launch()

        startLearnSession(app)

        let position = app.staticTexts["session-position"]
        XCTAssertTrue(position.waitForExistence(timeout: timeout))
        let count = try integers(in: position.label, matching: #"^Question (\d+) of (\d+) in this session$"#)[1]
        XCTAssertGreaterThan(count, 1, "a one-question session cannot observe a keyboard skip")

        app.typeKey("s", modifierFlags: [])
        expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Question 2 of "), evaluatedWith: position)
        waitForExpectations(timeout: timeout)

        // Key 1 picks option 1; tap-to-answer types commit on it, the rest
        // need Check Answer. On a two-question session this is the last
        // question, whose primary button reads "Finish session" (C6).
        app.typeKey("1", modifierFlags: [])
        tapCheckAnswerIfPresent(app)
        let advanced = app.buttons["Next question"]
        let finished = app.buttons["Finish session"]
        XCTAssertTrue(
            advanced.waitForExistence(timeout: timeout) || finished.exists,
            "the number key never reached feedback"
        )
        XCTAssertTrue(
            app.buttons["question-choice-0"].value.map { "\($0)".contains("Selected") } ?? false,
            "key 1 did not select the first option"
        )
    }

    /// C10: the report sheet ends the flow in one tap. Sending dismisses back
    /// to the question with a confirmation, and Send stays above the keyboard
    /// while the detail field is focused.
    func testReportSendsFromAboveTheKeyboardAndConfirms() {
        let reportApp = XCUIApplication()
        reportApp.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        reportApp.launch()

        let heroStart = reportApp.buttons["today-hero-start"]
        XCTAssertTrue(heroStart.waitForExistence(timeout: timeout))
        heroStart.tap()
        let report = reportApp.buttons["question-report"]
        XCTAssertTrue(report.waitForExistence(timeout: timeout))
        report.tap()
        XCTAssertTrue(reportApp.staticTexts["Report question"].waitForExistence(timeout: timeout))

        let chip = reportApp.buttons["report-chip-typo"]
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        chip.tap()

        // The installed pack decides the prompt's length, so scroll the
        // sheet until the detail field is reachable before focusing it.
        let detail = reportApp.descendants(matching: .any)["Optional report detail"]
        XCTAssertTrue(detail.waitForExistence(timeout: timeout))
        let sheetScroll = reportApp.scrollViews["report-scroll"]
        for _ in 0..<3 {
            if detail.isHittable { break }
            sheetScroll.swipeUp()
        }
        XCTAssertTrue(detail.isHittable, "the report detail field is unreachable")
        detail.tap()

        let send = reportApp.buttons["report-send"]
        XCTAssertTrue(send.waitForExistence(timeout: timeout))
        XCTAssertTrue(send.isHittable, "the keyboard covers Send")

        detail.typeText("The marked answer is a typo.")
        send.tap()

        XCTAssertTrue(
            reportApp.descendants(matching: .any)["report-saved-confirmation"].waitForExistence(timeout: timeout),
            "sending showed no confirmation in the question screen"
        )
        XCTAssertFalse(reportApp.staticTexts["Report question"].exists, "the report sheet stayed open after sending")
        let backOnQuestion = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == YES"), object: report)
        XCTAssertEqual(XCTWaiter().wait(for: [backOnQuestion], timeout: timeout), .completed,
                       "sending did not return to the question screen")
    }

    /// The claim in `docs/WALKTHROUGH-2026-08-18.md` that the position survives
    /// a relaunch, observed rather than asserted.
    ///
    /// The StudyResumePosition tests cover pack-local indexing; this test
    /// exercises the link the claim actually rests on, which is that the answer
    /// reaches local storage and the next launch reads it back. The app writes
    /// to Application Support inside its own container, and `terminate()` kills
    /// only the process, so the second launch sees what the first one saved.
    func testAnsweringAQuestionMovesTheCourseForwardAcrossARelaunch() throws {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        app.launch()

        let before = try todayCounters(app)
        let answered = try answerOneQuestion(app)

        let endSession = app.buttons["session-end"]
        XCTAssertTrue(endSession.waitForExistence(timeout: timeout))
        endSession.tap()

        // Terminating mid-write would prove nothing, so wait for the
        // completed local checkpoint before killing the process.
        let savedStatus = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND label == %@", "global-progress-status", "local progress saved"))
            .firstMatch
        XCTAssertTrue(savedStatus.waitForExistence(timeout: timeout * 2), "progress was not safely checkpointed before relaunch")
        app.terminate()
        let relaunchedApp = XCUIApplication()
        relaunchedApp.launchEnvironment["QUIZZLER_UI_TEST_LOCAL_PROGRESS"] = "enabled"
        relaunchedApp.launch()

        let after = try todayCounters(relaunchedApp)
        XCTAssertEqual(after.count, before.count, "the installed pack changed between launches")
        XCTAssertEqual(after.answered, before.answered + 1, "the recorded answer did not survive the relaunch")
        // Wraps at the end of the pack, which is what `answered % count` means.
        XCTAssertEqual(
            after.number,
            before.number % before.count + 1,
            "the position did not advance across the relaunch"
        )

        // The counters could advance while the screen still served the same
        // question, so check the question itself.
        if before.count > 1 {
            XCTAssertNotEqual(
                try startReview(relaunchedApp),
                answered,
                "the relaunched session re-served the answered question"
            )
        }
    }

    /// C13: manual refresh is a pull gesture on Today, not a hidden tap on
    /// the status badge. The scripted repository succeeds its startup baseline
    /// `synchronize()` and then follows the script, so a pull that runs
    /// synchronization is observable as the badge leaving "Synced" for the
    /// scripted pending state.
    func testTodayPullToRefreshRunsSynchronization() {
        let app = XCUIApplication()
        app.launchEnvironment["QUIZZLER_UI_TEST_CLOUD_STATUS"] = "sync-pending"
        app.launch()

        let syncedBadge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND label == %@", "global-progress-status", "Synced"))
            .firstMatch
        XCTAssertTrue(
            syncedBadge.waitForExistence(timeout: timeout * 2),
            "the scripted startup synchronize() never reported 'Synced'"
        )

        let pendingBadge = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ AND label == %@", "global-progress-status", "progress saved here · sync pending"))
            .firstMatch

        // Drag from the top of the hero card, the first scroll content, down
        // through the scroll view to trip the refresh control.
        let hero = app.buttons["today-hero-start"]
        XCTAssertTrue(hero.waitForExistence(timeout: timeout))
        let pullStart = hero.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
        let pullEnd = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
        for _ in 0..<2 {
            pullStart.press(forDuration: 0.3, thenDragTo: pullEnd)
            if pendingBadge.waitForExistence(timeout: timeout) { break }
        }
        XCTAssertTrue(
            pendingBadge.exists,
            "pull to refresh on Today did not run synchronization"
        )
    }
}
