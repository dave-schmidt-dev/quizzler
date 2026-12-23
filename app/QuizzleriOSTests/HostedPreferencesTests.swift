import XCTest
@testable import QuizzleriOS

/// Study preferences and the notes that explain them, driven through the real
/// Launchpad without a UI-test runner (INV-14).
@MainActor
final class HostedPreferencesTests: XCTestCase {
    private var launchpad: HostedLaunchpad!
    private var screen: HostedScreen { launchpad.screen }

    override func tearDown() async throws {
        launchpad?.close()
        launchpad = nil
    }

    func testSettingsDefaultSessionLengthChangesServedBatch() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("Settings")
        try await screen.choose("20 questions", from: "settings-default-session-limit")
        let adopted = await screen.wait {
            self.screen.find("settings-default-session-limit")?.label.contains("20 questions") == true
        }
        XCTAssertTrue(adopted, "the Settings default did not change")
        try await screen.tap("Today")
        try await screen.tap("today-hero-start")
        let count = try await launchpad.position().count
        XCTAssertEqual(count, 20)
    }

    func testScheduledReviewToggleKeepsAnOfferThatIsNotAReview() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.require("Ready to learn")
        try await screen.tap("Settings")
        let before = try await screen.require("settings-scheduled-review")
        XCTAssertEqual(before.value, "1", "scheduled review is not on by default")
        try await screen.tap("settings-scheduled-review")
        let off = await screen.wait { self.screen.find("settings-scheduled-review")?.value == "0" }
        XCTAssertTrue(off)
        try await screen.tap("Today")
        try await screen.require("Ready to learn")
    }

    func testScheduledReviewToggleHidesAndRestoresADueReview() async throws {
        launchpad = try await HostedLaunchpad(dueQuestions: 3)
        let offersReview = { self.screen.elements.contains { $0.label.hasPrefix("Scheduled review") } }
        let offered = await screen.wait(until: offersReview)
        XCTAssertTrue(offered, "three due questions produced no review offer")
        for isOn in [false, true] {
            try await screen.tap("Settings")
            try await screen.tap("settings-scheduled-review")
            let value = isOn ? "1" : "0"
            let switched = await screen.wait { self.screen.find("settings-scheduled-review")?.value == value }
            XCTAssertTrue(switched, "the switch did not reach \(value)")
            try await screen.tap("Today")
            let followed = await screen.wait { self.screen.exists("today-hero-start") && offersReview() == isOn }
            XCTAssertTrue(followed, "with scheduled review \(isOn ? "on" : "off"), Today kept the other offer")
        }
    }

    func testProgressNotesLiveInInfoPopovers() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("Progress")
        try await expectNote("info-coverage", "Distinct pack questions encountered")
        try await expectNote("info-attempts", "Total answers submitted (not distinct questions)")
        try await expectNote("info-history-bound", "History is bounded to roughly the last 200 answers.")
    }

    func testScheduledReviewPausedNoteLivesInAnInfoPopover() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("Settings")
        try await screen.tap("settings-scheduled-review")
        try await screen.tap("Progress")
        try await expectNote(
            "info-scheduled-paused",
            "Previously seen questions stay saved. Turn it on in Settings to resume scheduled review."
        )
    }

    func testTodaySessionLengthNoteAndHowReviewsWork() async throws {
        launchpad = try await HostedLaunchpad()
        try await expectReviewsExplanation(from: "today-how-reviews-work")
        try await expectNote(
            "info-session-length",
            "Applies to the next session only. Set the default in Settings."
        )
    }

    func testSettingsCaptionsAreSectionFooters() async throws {
        launchpad = try await HostedLaunchpad()
        try await screen.tap("Settings")
        try await screen.require("settings-default-session-limit")
        XCTAssertTrue(screen.exists("settings-scheduled-review"))
        XCTAssertTrue(screen.exists("settings-maximum-leitner-level"))
        for caption in [
            "Maximum questions for each new session. Today can choose a different limit once.",
            "Scheduled review of previously seen questions.",
            "Correct answers stop at this level. Lowering the maximum brings longer review dates forward."
        ] {
            XCTAssertTrue(screen.exists(caption), caption)
        }
        XCTAssertTrue(screen.elements.contains {
            $0.label.hasPrefix("Question packs and your selected course stay on this device.")
        })
        try await expectReviewsExplanation(from: "settings-how-reviews-work")
    }

    func testLabPinnedLockerNoteLivesInAnInfoPopover() async throws {
        launchpad = try await HostedLaunchpad(extraCourses: ["cysa-plus"])
        try await screen.tap("today-change-course")
        try await screen.require("courses-heading")
        let card = try XCTUnwrap(screen.elements.first { $0.identifier.hasPrefix("course-card-cysa-plus/") })
        try await screen.tap(card.identifier)
        try await screen.tap("today-learning-lab")
        try await screen.tap("lab-lesson-continue")
        for check in ["check-auth-record-observation", "check-phishing-inference",
                      "check-process-observation", "check-scope-inference"] {
            try await screen.tap("lab-check-\(check)")
        }
        try await screen.tap("lab-concept-continue")
        try await screen.require("lab-submit-handoff")
        try await expectNote(
            "info-lab-pins",
            "Pin at least two distinct sources (e.g. Authentication + Endpoint)."
        )
    }

    /// The note is absent until its button is used, then reads in full.
    private func expectNote(_ button: String, _ note: String) async throws {
        try await screen.require(button)
        XCTAssertFalse(screen.exists(note), "the note is still inline: \(note)")
        try await screen.tap(button)
        let message = try await screen.require("\(button)-message")
        XCTAssertEqual(message.label, note)
        await screen.dismissPresented()
        let closed = await screen.wait { !self.screen.exists("\(button)-message") }
        XCTAssertTrue(closed, "\(button) did not close")
    }

    private func expectReviewsExplanation(from link: String) async throws {
        try await screen.tap(link)
        try await screen.require("scheduled-reviews-done")
        try await screen.require("scheduled-reviews-wikipedia-link")
        try await screen.tap("scheduled-reviews-done")
        let closed = await screen.wait { !self.screen.exists("scheduled-reviews-done") }
        XCTAssertTrue(closed, "the explanation did not close")
    }
}
