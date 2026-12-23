import SwiftUI
import XCTest
@testable import QuizzleriOS

/// The offline fixture's study loop, labels and sizes, read from its
/// accessibility tree. These replaced XCUITest journeys that asserted only
/// view state (INV-14).
@MainActor
final class HostedFixtureTests: XCTestCase {
    private var screen: HostedScreen!

    private func host(
        size: CGSize = CGSize(width: 393, height: 852), contentSize: UIContentSizeCategory = .large
    ) async throws {
        screen = try await HostedScreen(UITestFixtureView(), size: size, contentSize: contentSize)
        try await screen.require("fixture-title")
    }

    override func tearDown() async throws {
        screen?.close()
        screen = nil
    }

    func testSelectsPackAndModeThenAnswersEverySeededType() async throws {
        try await host()
        try await screen.tap("fixture-select-pack")
        try await screen.tap("Security+")
        try await screen.tap("fixture-select-mode")
        try await screen.tap("Normal review")
        try await screen.tap("fixture-start-review")

        let types = ["Single choice", "Scenario single choice", "Select all", "True or false", "Matching"]
        for (index, type) in types.enumerated() {
            let shown = try await screen.require("fixture-question-type")
            XCTAssertEqual(shown.label, type)
            try await screen.tap("fixture-answer")
            if index == 0 {
                try await screen.tap("Retry missed")
                let retried = try await screen.require("fixture-question-type")
                XCTAssertEqual(retried.label, type, "retry served a different question")
                try await screen.tap("fixture-answer")
                let attempts = try await screen.require("fixture-attempt-count")
                XCTAssertEqual(attempts.label, "Attempts recorded: 2")
            }
            try await screen.tap(index == types.count - 1 ? "Finish Session" : "Next question")
        }
        let completion = try await screen.require("fixture-completion")
        XCTAssertEqual(completion.label, "Session complete")
    }

    func testReportPreviewsContextBeforeQueueing() async throws {
        try await host()
        try await screen.tap("fixture-start-review")
        try await screen.tap("fixture-report")
        try await screen.require("fixture-report-preview")
        XCTAssertTrue(screen.exists("Reports include question context only."))
        try await screen.tap("fixture-queue-report")
        try await screen.require("fixture-question-prompt")
    }

    func testPendingConflictAndOfflineRecoveryAreVisibleAndRetryable() async throws {
        try await host()
        try await screen.tap("fixture-start-review")
        try await screen.tap("fixture-pending-sync")
        var status = try await screen.require("fixture-sync-status")
        XCTAssertEqual(status.label, "Pending sync")
        try await screen.tap("fixture-offline-recovery")
        status = try await screen.require("fixture-sync-status")
        XCTAssertEqual(status.label, "Offline recovery ready")
        try await screen.tap("fixture-sync-retry")

        try await screen.tap("fixture-start-review")
        try await screen.tap("fixture-conflict")
        status = try await screen.require("fixture-sync-status")
        XCTAssertEqual(status.label, "Conflict detected")
        try await screen.tap("fixture-sync-retry")
        try await screen.require("fixture-start-review")
    }

    func testVoiceOverLabelsAndFocusOrder() async throws {
        try await host()
        let order = ["fixture-title", "Today", "fixture-select-pack", "fixture-select-mode",
                     "fixture-start-review", "fixture-sync-state"]
        let spoken = screen.elements.filter { order.contains($0.identifier) || $0.label == "Today" }
        XCTAssertEqual(spoken.map(\.label), ["Quizzler UI fixture", "Today", "Select pack", "Select mode",
                                             "Start review", "Sync state"])
        XCTAssertEqual(spoken.map(\.frame.minY), spoken.map(\.frame.minY).sorted(), "reading order is not top to bottom")
        XCTAssertTrue(spoken[1].traits.contains(.header))
        XCTAssertTrue(spoken.dropFirst(2).allSatisfy { $0.traits.contains(.button) })
    }

    func testLargestDynamicTypeKeepsLabelsAndControlsReachable() async throws {
        try await host()
        let regular = try await screen.require("Deterministic offline study fixture").frame.height
        screen.close()
        try await host(contentSize: .accessibilityExtraExtraExtraLarge)
        let largest = try await screen.require("Deterministic offline study fixture").frame.height
        XCTAssertGreaterThan(largest, regular, "the text did not grow, so this proves nothing about Dynamic Type")
        for label in ["Select pack", "Select mode", "Start review", "Sync state"] {
            let control = try await screen.require(label)
            XCTAssertTrue(screen.bounds.contains(control.frame), "\(label) is off screen at \(control.frame)")
        }
    }

    func testFitsPhoneAndPadInBothOrientations() async throws {
        for size in [CGSize(width: 393, height: 852), CGSize(width: 820, height: 1180)] {
            for shape in [size, CGSize(width: size.height, height: size.width)] {
                try await host(size: shape)
                for name in ["fixture-title", "fixture-select-pack", "fixture-select-mode", "fixture-start-review"] {
                    let element = try await screen.require(name)
                    XCTAssertGreaterThanOrEqual(element.frame.minX, 0, "\(name) at \(shape)")
                    XCTAssertLessThanOrEqual(element.frame.maxX, shape.width, "\(name) at \(shape)")
                }
                screen.close()
            }
        }
    }

    func testControlsMeetFortyFourPointTouchTarget() async throws {
        try await host()
        for label in ["Select pack", "Select mode", "Start review", "Sync state"] {
            let frame = try await screen.require(label).frame
            XCTAssertGreaterThanOrEqual(frame.height, 44, label)
            XCTAssertGreaterThanOrEqual(frame.width, 44, label)
        }
    }
}
