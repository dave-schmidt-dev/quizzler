import XCTest
@testable import QuizzleriOS

/// Today, the session and its summary, driven through the real Launchpad
/// without a UI-test runner (INV-14).
@MainActor
final class HostedLaunchpadTests: XCTestCase {
    private var launchpad: HostedLaunchpad!
    private var screen: HostedScreen { launchpad.screen }

    override func tearDown() async throws {
        launchpad?.close()
        launchpad = nil
    }

    func testTodayActionSurfacesPublishLimitsAndRetryAvailability() async throws {
        launchpad = try await HostedLaunchpad()
        let hero = try await screen.require("today-hero-start")
        XCTAssertEqual(hero.label, "Start learning")
        XCTAssertEqual(hero.value, "Question 1 of 45", "the hero carries the position while the Learn row is hidden")
        XCTAssertFalse(screen.exists("today-learn-new"))
        let retry = try await screen.require("today-retry-missed")
        XCTAssertEqual(retry.value, "No missed questions")
        let length = try await screen.require("today-session-length")
        XCTAssertEqual(length.value, "Up to 10 questions")
        for control in [hero, retry, length] {
            XCTAssertGreaterThanOrEqual(control.frame.height + 0.001, 44, control.identifier)
        }
    }

    func testRetryRowCountsAMissedAnswer() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-hero-start")
        try await launchpad.answer(correctly: false)
        try await screen.tap("session-end")
        // Read at once: the count must not dip while the answer is being saved.
        let retry = try await screen.require("today-retry-missed")
        XCTAssertEqual(retry.value, "Next session: 1 of 1 missed questions")
    }

    func testReportButtonGrowsWithItsIcon() async throws {
        launchpad = try await HostedLaunchpad(contentSize: .accessibilityExtraExtraExtraLarge)
        try await screen.tap("today-hero-start")
        let report = try await screen.require("question-report")
        XCTAssertGreaterThan(report.frame.height, 44, "the icon outgrew its button")
        XCTAssertTrue(screen.bounds.contains(report.frame))
    }

    func testCloudSyncSucceedingReportsProgressSynced() async throws {
        launchpad = try await HostedLaunchpad(cloudStatus: .synced)
        try await screen.tap("today-hero-start")
        try await launchpad.answer()
        try await screen.tap("session-end")
        let synced = await screen.wait { self.screen.find("global-progress-status")?.label == "Synced" }
        XCTAssertTrue(synced, "a successful sync never reported Synced")
        let badge = try await screen.require("global-progress-status")
        XCTAssertTrue(badge.traits.contains(.button), "the badge is not a control")
        XCTAssertGreaterThanOrEqual(badge.frame.height, 44)
        try await screen.tap("global-progress-status")
        try await screen.require("global-progress-status")
    }

    func testCloudSyncFailingReportsSyncPendingAsAWarning() async throws {
        launchpad = try await HostedLaunchpad(cloudStatus: .syncPending)
        try await screen.tap("today-hero-start")
        try await launchpad.answer()
        try await screen.tap("session-end")
        let pending = "progress saved here · sync pending"
        let reported = await screen.wait { self.screen.find("global-progress-status")?.label == pending }
        XCTAssertTrue(reported, "a failed sync never reported pending")
        // C13: the answer is safe on the device, so this is not a failure.
        let badge = try await screen.require("global-progress-status")
        XCTAssertEqual(badge.value, "warning")
        XCTAssertTrue(badge.traits.contains(.button), "pending sync has no retry control")
    }

    func testPendingSyncSucceedsOnRetry() async throws {
        launchpad = try await HostedLaunchpad(cloudStatus: .syncPendingThenSynced)
        let baseline = await screen.wait { self.screen.find("global-progress-status")?.label == "Synced" }
        XCTAssertTrue(baseline, "the launch sync never reported Synced")
        try await screen.tap("today-hero-start")
        try await launchpad.answer()
        try await screen.require("progress saved here · sync pending")
        try await screen.tap("global-progress-status")
        let cleared = await screen.wait { !self.screen.exists("progress saved here · sync pending") }
        XCTAssertTrue(cleared, "tapping the pending badge did not retry")
        try await screen.tap("session-end")
        let synced = await screen.wait { self.screen.find("global-progress-status")?.label == "Synced" }
        XCTAssertTrue(synced, "the retried sync never reported Synced")
    }

    /// `finishQuestion` once wrapped around forever, so no session ever ended.
    func testAFullSessionEndsOnTheSummaryInsteadOfWrappingForever() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-hero-start")
        let count = try await launchpad.position().count
        XCTAssertEqual(count, 10)
        for number in 1...count {
            let position = try await launchpad.position()
            XCTAssertEqual(position.number, number)
            try await launchpad.answer(correctly: number != 3)
            let last = number == count
            XCTAssertEqual(screen.exists("Finish session"), last, "question \(number)")
            XCTAssertEqual(screen.exists("Next question"), !last, "question \(number)")
            try await screen.tap(last ? "Finish session" : "Next question")
        }
        let heading = try await screen.require("session-complete-heading")
        XCTAssertEqual(heading.label, "9 of 10 right")
        XCTAssertTrue(screen.exists("global-progress-status"), "the summary has no sync status")
        XCTAssertTrue(screen.exists("Return to Today"))
        XCTAssertTrue(screen.exists("Continue to next session"))
        XCTAssertTrue(screen.exists("Retry the 1 missed"))

        let missed = try await screen.require("session-missed-row-0")
        try await screen.tap("session-missed-row-0")
        let prompt = try await screen.require("missed-detail-prompt")
        XCTAssertEqual(prompt.label, missed.label, "the row opened a different question")
        XCTAssertTrue(screen.exists("missed-detail-correct-answer"))
        XCTAssertTrue(screen.exists("missed-detail-explanation"))
        try await screen.tap("missed-detail-done")
        let closed = await screen.wait { !self.screen.exists("missed-detail-prompt") }
        XCTAssertTrue(closed, "the missed detail never closed")
        XCTAssertTrue(screen.exists("Retry the 1 missed"), "closing the detail lost the summary")
    }

    func testASessionShowsItsPositionAndNamesTheRightAnswerAfterChecking() async throws {
        launchpad = try await HostedLaunchpad(cloudStatus: .synced)
        let synced = await screen.wait { self.screen.find("global-progress-status")?.label == "Synced" }
        XCTAssertTrue(synced)
        try await screen.tap("today-hero-start")

        let position = try await screen.require("session-position")
        XCTAssertEqual(position.label, "Question 1 of 10 in this session")
        XCTAssertEqual(position.value, "1/10")
        let exit = try await screen.require("session-end")
        XCTAssertLessThanOrEqual(exit.frame.maxX, position.frame.minX, "the position overlaps the exit")
        XCTAssertFalse(screen.exists("global-progress-status"), "a synced session header shows a sync status")
        XCTAssertFalse(screen.exists("question-leitner-card"))
        XCTAssertFalse(screen.exists("question-leitner-pie"), "the schedule shows before an answer")
        for index in 0..<4 {
            let choice = try await screen.require("question-choice-\(index)")
            XCTAssertEqual(choice.value, "Not selected", "a row is marked before checking")
        }

        try await launchpad.answer(correctly: false)
        let verdict = try await screen.require("question-verdict")
        XCTAssertEqual(verdict.label, "Incorrect")
        XCTAssertTrue(screen.bounds.contains(verdict.frame), "the verdict needs a scroll")
        XCTAssertEqual(screen.find("question-choice-0")?.value, "Not selected, correct")
        XCTAssertEqual(screen.find("question-choice-1")?.value, "Selected, your answer")
        XCTAssertTrue(screen.exists("question-leitner-pie"))
        // Reading order: prompt, verdict, choices, explanation, schedule.
        let shown = ["question-prompt", "question-verdict", "question-choice-0", "question-explanation",
                     "question-leitner-pie"].compactMap { self.screen.find($0)?.frame.minY }
        XCTAssertEqual(shown.count, 5)
        XCTAssertEqual(shown, shown.sorted())
        let feedback = try await launchpad.position()
        XCTAssertEqual(feedback.number, 1)
        XCTAssertEqual(feedback.count, 10)

        try await screen.tap("Next question")
        let advanced = await screen.wait { self.screen.find("session-position")?.value == "2/10" }
        XCTAssertTrue(advanced, "the count did not advance")
    }

    func testLeavingAtQuestionThreeAndResumingKeepsThePlan() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-hero-start")
        for _ in 0..<2 {
            try await launchpad.answer()
            try await screen.tap("Next question")
        }
        let third = await screen.wait { self.screen.find("session-position")?.value == "3/10" }
        XCTAssertTrue(third)
        let question = try await screen.require("question-report").value
        try await screen.tap("session-end")
        let resume = try await screen.require("today-resume-session")
        XCTAssertEqual(resume.label, "Resume session · 3 of 10")
        try await screen.tap("today-resume-session")
        let position = try await launchpad.position()
        XCTAssertEqual(position.number, 3)
        XCTAssertEqual(position.count, 10)
        let resumed = try await screen.require("question-report")
        XCTAssertEqual(resumed.value, question, "resuming served a different question")
    }

    func testReportButtonKeepsItsLabelIdentityAndTouchTarget() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("today-hero-start")
        let report = try await screen.require("question-report")
        XCTAssertEqual(report.label, "Report")
        XCTAssertEqual(report.value, "Question ID synthetic-core::syn-q001")
        XCTAssertGreaterThanOrEqual(report.frame.width, 44)
        XCTAssertGreaterThanOrEqual(report.frame.height, 44)
    }

    func testLearningLabRowAppearsOnlyWhileTheCySACourseIsSelected() async throws {
        launchpad = try await HostedLaunchpad(extraCourses: ["cysa-plus"])
        try await select(course: "course-card-synthetic/")
        XCTAssertFalse(screen.exists("today-learning-lab"), "the lab row shows for another course")
        try await select(course: "course-card-cysa-plus/")
        try await screen.require("today-learning-lab")
    }

    private func select(course prefix: String) async throws {
        try await screen.tap("today-change-course")
        try await screen.require("courses-heading")
        let card = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix(prefix) }, "no \(prefix) card")
        try await screen.tap(card.identifier)
        let returned = await screen.wait { !self.screen.exists("courses-heading") && self.screen.exists("today-hero-start") }
        XCTAssertTrue(returned, "choosing a course did not return to Today")
    }
}
