import XCTest
@testable import QuizzleriOS

/// The pinned header, course switcher, report sheet and history sheet: where
/// they sit, what they say, and that scrolling never covers them. Replaced
/// XCUITest journeys (INV-14); scrolling here moves the real scroll view.
@MainActor
final class HostedNavigationTests: XCTestCase {
    /// The iPhone SE's logical size, small enough that a question scrolls.
    private static let smallPhone = CGSize(width: 320, height: 568)

    private var launchpad: HostedLaunchpad!
    private var screen: HostedScreen { launchpad.screen }

    override func tearDown() async throws {
        launchpad?.close()
        launchpad = nil
    }

    func testTodayShowsTheThreeTabsAndOneHeaderRow() async throws {
        launchpad = try await HostedLaunchpad()
        for tab in ["Today", "Progress", "Settings"] {
            let button = try await screen.require(tab)
            XCTAssertTrue(screen.bounds.contains(button.frame), "\(tab) is off screen")
        }
        for state in ["Question", "Feedback", "Results"] {
            XCTAssertFalse(screen.exists(state), "\(state) must not be a navigation control")
        }
        let hero = try await screen.require("today-hero-start")
        XCTAssertTrue(screen.bounds.contains(hero.frame), "the hero needs a scroll")
        XCTAssertFalse(screen.exists("Ready when you are"), "Today leads with a greeting")
        try await assertShareTopRow("today-change-course", "global-progress-status")
        try await screen.tap("today-hero-start")
        try await screen.require("question-report")
        XCTAssertTrue(screen.exists("global-progress-status"), "the question lost the sync status")
    }

    func testCourseControlOpensYourCoursesAndReturns() async throws {
        launchpad = try await HostedLaunchpad()
        try await assertTouchTarget("today-change-course")
        try await screen.tap("today-change-course")
        try await screen.require("courses-heading")
        // The push slides in, so wait for the one control to land on screen.
        let landed = await screen.wait {
            let controls = self.screen.elements.filter { $0.identifier == "courses-back-to-today" }
            return controls.count == 1 && self.screen.bounds.contains(controls[0].frame)
        }
        XCTAssertTrue(landed, "Your courses needs exactly one Back to Today control on screen")
        let heading = try await screen.require("courses-heading")
        XCTAssertEqual(heading.label, "Your courses")
        XCTAssertEqual(
            screen.elements.filter { $0.label == "Your courses" }.count, 1, "a system navigation bar repeats the title"
        )
        try await assertTouchTarget("courses-back-to-today")
        try await assertShareTopRow("courses-back-to-today", "global-progress-status")
        let back = try await screen.require("courses-back-to-today")
        XCTAssertGreaterThan(heading.frame.minY, back.frame.maxY, "the heading sits under the header")
        try await screen.tap("courses-back-to-today")
        try await screen.require("today-change-course")
        let left = await screen.wait { !self.screen.exists("courses-back-to-today") }
        XCTAssertTrue(left, "Your courses stayed after returning")
    }

    /// Progress starts the same retry Today does, and keeps the sync status.
    func testProgressRetriesAMissedAnswer() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-hero-start")
        try await launchpad.answer(correctly: false)
        try await screen.tap("session-end")
        try await screen.require("today-hero-start")

        try await screen.tap("Progress")
        try await screen.require("Questions seen")
        XCTAssertTrue(screen.exists("global-progress-status"), "Progress lost the sync status")
        let retry = try await screen.require("progress-retry-missed")
        XCTAssertTrue(screen.bounds.contains(retry.frame), "retry needs a scroll")
        try await screen.tap("progress-retry-missed")
        let count = try await launchpad.position().count
        XCTAssertEqual(count, 1, "the retry session is not the one missed question")
    }

    func testSettingsShowsItsControlsOneSyncStatusAndOneVersion() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("Settings")
        for name in ["settings-default-session-limit", "settings-scheduled-review", "settings-maximum-leitner-level"] {
            let control = try await screen.require(name)
            XCTAssertTrue(screen.bounds.contains(control.frame), "\(name) needs a scroll")
        }
        let level = try await screen.require("settings-maximum-leitner-level")
        XCTAssertTrue((level.label + level.value).contains("5"), "the level is not stated: \(level.label) \(level.value)")

        let count = { (name: String) in self.screen.elements.filter { $0.identifier == name }.count }
        XCTAssertEqual(count("global-progress-status"), 1)
        XCTAssertEqual(count("settings-progress-status"), 0, "Settings repeats the shared sync status")
        XCTAssertEqual(count("settings-app-version"), 1)
        let version = try await screen.require("settings-app-version")
        XCTAssertNotNil(version.label.wholeMatch(of: /Quizzler \d+\.\d+\.\d+ \(\d+\)/), version.label)
    }

    func testReportSheetPreviewsTheQuestionWithoutRepeatingTheHeader() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-hero-start")
        let badges = { self.screen.elements.filter { $0.identifier == "global-progress-status" }.count }
        try await screen.require("global-progress-status")
        let before = badges()
        let prompt = try await screen.require("question-prompt").label
        try await screen.tap("question-report")
        try await screen.require("Report question")
        XCTAssertTrue(screen.elements.contains { $0.label.contains("Question: \(prompt)") }, "the sheet hides the question")
        XCTAssertFalse(screen.exists("report-header-context"), "the sheet repeats the course id")
        XCTAssertEqual(badges(), before, "the sheet repeats the sync status")
        try await screen.tap("Cancel")
        let closed = await screen.wait { !self.screen.exists("Report question") }
        XCTAssertTrue(closed)
    }

    func testReviewExplanationStatesTheRules() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-how-reviews-work")
        let link = try await screen.require("scheduled-reviews-wikipedia-link")
        XCTAssertTrue(link.label.localizedCaseInsensitiveContains("Spaced repetition on Wikipedia"))
        for rule in ["correct answer moves up one level", "session length is a maximum"] {
            XCTAssertTrue(screen.elements.contains { $0.label.localizedCaseInsensitiveContains(rule) }, rule)
        }
    }

    func testHistoryIsReachableAboveTheBottomBarAndOpensItsSheet() async throws {
        launchpad = try await HostedLaunchpad(size: Self.smallPhone)
        try await screen.tap("today-hero-start")
        try await screen.require("question-choice-0")
        XCTAssertFalse(screen.exists("session-context"), "course study shows a session mode label")
        try await launchpad.answer()
        let pie = try await screen.require("question-leitner-pie")
        XCTAssertNotNil(pie.label.wholeMatch(of: /Leitner level \d+ of \d+/), pie.label)
        XCTAssertFalse(screen.exists("question-why-this"), "only scheduled reviews explain why")

        let moved = await screen.scroll()
        XCTAssertGreaterThan(moved, 0, "feedback fits, so this proves nothing about scrolling")
        let history = try await screen.require("question-view-history")
        let report = try await screen.require("question-report")
        XCTAssertLessThanOrEqual(history.frame.maxY, report.frame.minY, "View history stays behind the bottom bar")

        try await screen.tap("question-view-history")
        try await screen.require("question-history-empty")
        XCTAssertTrue(screen.elements.contains { $0.label.contains("Earlier review history is unavailable") })
        try await screen.tap("Done")
        let closed = await screen.wait { !self.screen.exists("question-history-empty") }
        XCTAssertTrue(closed)
    }

    func testHeaderStaysPutWhileTheQuestionScrolls() async throws {
        launchpad = try await HostedLaunchpad(size: Self.smallPhone)
        try await screen.tap("today-hero-start")
        try await launchpad.answer()
        let before = try await screen.require("session-end").frame
        let moved = await screen.scroll()
        XCTAssertGreaterThan(moved, 0, "feedback fits, so this proves nothing about scrolling")
        let after = try await screen.require("session-end").frame
        XCTAssertEqual(after, before, "the exit scrolled with the question")
        try await assertTouchTarget("session-end")
        try await assertShareTopRow("session-end", "session-position")
        try await assertShareTopRow("session-position", "global-progress-status")
        try await screen.tap("session-end")
        try await screen.require("today-hero-start")
    }

    func testEachQuestionStartsBelowTheHeaderAfterEntryAndSkip() async throws {
        launchpad = try await HostedLaunchpad(size: Self.smallPhone)
        await screen.scroll()
        try await screen.tap("today-hero-start")
        try await assertQuestionStartsBelowHeader(number: 1)
        let moved = await screen.scroll()
        XCTAssertGreaterThan(moved, 0, "the question fits, so this proves nothing about scrolling")
        try await screen.tap("question-skip")
        try await assertQuestionStartsBelowHeader(number: 2)

        try await launchpad.answer()
        let feedbackMoved = await screen.scroll()
        XCTAssertGreaterThan(feedbackMoved, 0, "feedback fits, so this proves nothing about scrolling")
        try await screen.tap("Next question")
        try await assertQuestionStartsBelowHeader(number: 3)
    }

    private func assertQuestionStartsBelowHeader(number: Int) async throws {
        let arrived = await screen.wait { self.screen.find("session-position")?.value == "\(number)/10" }
        XCTAssertTrue(arrived, "question \(number) never appeared")
        let header = try await screen.require("session-end").frame
        let topic = try await screen.require("question-topic").frame
        let prompt = try await screen.require("question-prompt").frame
        XCTAssertGreaterThanOrEqual(topic.minY, header.maxY, "the topic is under the header")
        XCTAssertGreaterThan(prompt.minY, topic.minY)
        XCTAssertLessThan(topic.minY - header.maxY, 60, "the question did not start at its top")
    }

    private func assertTouchTarget(_ name: String) async throws {
        let frame = try await screen.require(name).frame
        XCTAssertGreaterThanOrEqual(frame.width, 44, name)
        XCTAssertGreaterThanOrEqual(frame.height, 44, name)
        XCTAssertTrue(screen.bounds.contains(frame), "\(name) is off screen")
    }

    private func assertShareTopRow(_ leading: String, _ trailing: String) async throws {
        let left = try await screen.require(leading).frame
        let right = try await screen.require(trailing).frame
        XCTAssertLessThanOrEqual(left.maxX, right.minX, "\(leading) overlaps \(trailing)")
        XCTAssertLessThan(left.minY, right.maxY, "\(leading) and \(trailing) are on different rows")
        XCTAssertGreaterThan(left.maxY, right.minY, "\(leading) and \(trailing) are on different rows")
    }
}
