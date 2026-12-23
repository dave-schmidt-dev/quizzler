import SwiftUI
import XCTest
import QuizzlerKit
@testable import QuizzleriOS

/// Every screen that waits: it says what it waits for, fits a small phone, and
/// stops waiting as soon as the work is done.
@MainActor
final class LoadingHostTests: XCTestCase {
    private static let sizes = [CGSize(width: 393, height: 852), CGSize(width: 320, height: 568)]

    private var screen: HostedScreen!
    private var holds: [MaximumLevelChangeGate] = []

    override func tearDown() async throws {
        for hold in holds { await hold.release() }
        holds = []
        screen?.close()
        screen = nil
    }

    func testPackLoadingShowsUntilThePacksArrive() async throws {
        for size in Self.sizes {
            let gate = DispatchSemaphore(value: 0)
            // The load blocks a shared thread, so free it however this ends.
            defer { gate.signal() }
            let packs = SyntheticStudyPack.makeLoader(count: 5)
            screen = try await HostedScreen(launchpad(loading: { gate.wait(); return packs() }), size: size)
            let wait = try await screen.require("Loading question packs")
            assertOnScreen(wait)
            XCTAssertFalse(screen.exists("today-hero-start"))

            gate.signal()
            try await screen.require("today-hero-start")
            XCTAssertFalse(screen.exists("Loading question packs"), "the loader outlived the wait")
            screen.close()
        }
    }

    func testAFailedPackLoadStatesTheReasonAndWhatToDo() async throws {
        screen = try await HostedScreen(launchpad(loading: { ([], [], nil) }))
        try await screen.require("No questions available")
        XCTAssertFalse(screen.exists("Loading question packs"))
        let reason = try await screen.require("no-pack-reason")
        XCTAssertFalse(reason.label.isEmpty)
        XCTAssertTrue(screen.exists("Question packs are added when the app is built. Install a pack and build again."))
    }

    func testPreparingReviewsShowsUntilProgressIsReady() async throws {
        for size in Self.sizes {
            let hold = makeHold()
            screen = try await HostedScreen(
                launchpad(repository: HeldProgressRepository(hold), loading: SyntheticStudyPack.makeLoader(count: 5)),
                size: size
            )
            let wait = try await screen.require("Preparing your reviews…")
            assertOnScreen(wait)
            XCTAssertFalse(screen.exists("Progress setup needs attention"), "this is the error branch, not the wait")

            await hold.release()
            try await screen.require("today-hero-start")
            XCTAssertFalse(screen.exists("Preparing your reviews…"))
            screen.close()
        }
    }

    func testQuestionHistoryShowsUntilItLoads() async throws {
        let hold = makeHold()
        screen = try await HostedScreen(QuestionReviewHistorySheet(
            identity: SeededStudyData.questions[0].identity,
            repository: HeldProgressRepository(hold),
            purpose: .history,
            scheduledState: nil,
            maximumLevel: 5,
            answerTimestamp: nil
        ), size: Self.sizes[1])
        let wait = try await screen.require("Loading history…")
        assertOnScreen(wait)
        await hold.release()
        try await screen.require("question-history-empty")
        XCTAssertFalse(screen.exists("Loading history…"))
    }

    func testSavingAReportShowsUntilItIsQueued() async throws {
        let hold = makeHold()
        let question = SeededStudyData.questions[0]
        screen = try await HostedScreen(ReportQuestionView(
            context: ReportQuestionContext(
                identity: question.identity, qid: question.qid, questionType: question.question.type,
                appVersion: "1.0", build: "1", selectedResponse: "None", prompt: question.prompt, options: []
            ),
            repository: HeldProgressRepository(hold)
        ), size: Self.sizes[1])
        try await screen.tap("report-chip-typo")
        try await screen.tap("report-send")
        let wait = try await screen.require("Saving report")
        assertOnScreen(wait)
        await hold.release()
        let saved = await screen.wait { !self.screen.exists("Saving report") }
        XCTAssertTrue(saved)
    }

    func testSummaryNamesTheLocalSave() async throws {
        let session = ActiveSession(mode: .normal, questions: SeededStudyData.questions)
        screen = try await HostedScreen(SessionSummaryView(
            session: session, saving: true, saveFailed: false, syncPending: false, accountChanged: false,
            onRetrySave: {}, onRetryMissed: {}, onNext: {}, onDone: {}
        ), size: Self.sizes[1])
        let wait = try await screen.require("Saving progress locally")
        XCTAssertGreaterThanOrEqual(wait.frame.minX, 0)
        XCTAssertLessThanOrEqual(wait.frame.maxX, screen.bounds.maxX)
    }

    func testCheckingForReportsSaysSoAndBlocksASecondCheck() async throws {
        screen = try await HostedScreen(IssueCheckRow(isChecking: true, onCheck: {}), size: Self.sizes[1])
        let button = try await screen.require("issue-inbox-check-now")
        XCTAssertTrue(button.traits.contains(.notEnabled))
        let wait = try await screen.require("Checking for reports")
        assertOnScreen(wait)
        screen.close()

        screen = try await HostedScreen(IssueCheckRow(isChecking: false, onCheck: {}))
        let idle = try await screen.require("issue-inbox-check-now")
        XCTAssertFalse(idle.traits.contains(.notEnabled))
        XCTAssertFalse(screen.exists("Checking for reports"))
    }

    /// A row's motif is decoration: VoiceOver hears one element, not two.
    func testARowReadsAsOneElement() async throws {
        screen = try await HostedScreen(LoadingRow(text: "Applying the new maximum level"), size: Self.sizes[1])
        try await screen.require("Applying the new maximum level")
        XCTAssertEqual(screen.elements.count, 1)
        assertOnScreen(screen.elements[0])
    }

    /// A gate that tearDown opens, so a failed test leaves nothing suspended.
    private func makeHold() -> MaximumLevelChangeGate {
        let hold = MaximumLevelChangeGate()
        holds.append(hold)
        return hold
    }

    private func assertOnScreen(_ element: HostedScreen.Element, line: UInt = #line) {
        XCTAssertTrue(screen.bounds.contains(element.frame), "\(element.label) at \(element.frame)", line: line)
    }

    private func launchpad(
        repository: any LaunchpadProgressRepository = ControlledProgressRepository(),
        loading: @escaping @Sendable () -> (packs: [InstalledPack], failures: [PackLoadFailure], loadError: Error?)
    ) -> LaunchpadView {
        LaunchpadView(
            repository: repository,
            catalog: StudyCatalogModel(load: loading, selectionStore: SyntheticStudyPack.makeSelectionStore()),
            sessionStore: ActiveSessionStore(
                fileURL: FileManager.default.temporaryDirectory.appendingPathComponent("loading-\(UUID().uuidString).json")
            )
        )
    }
}

/// Holds its first call open until the gate is released, like a slow disk.
private struct HeldProgressRepository: LaunchpadProgressRepository {
    let syncMode: LaunchpadSyncMode = .local
    private let hold: MaximumLevelChangeGate
    private let base = ControlledProgressRepository()

    init(_ hold: MaximumLevelChangeGate) { self.hold = hold }

    func snapshot() async throws -> ProgressEnvelope {
        await hold.pause()
        return try await base.snapshot()
    }

    func reviewHistory(for identity: QuestionIdentity) async throws -> QuestionReviewHistory {
        await hold.pause()
        return .incomplete([])
    }

    func queueIssue(_ issue: QuestionIssue) async throws -> QuestionIssue {
        await hold.pause()
        return issue
    }

    func progressSnapshots() async -> AsyncStream<ProgressEnvelope> { AsyncStream { $0.finish() } }
    func save(_ session: SessionDetail) async throws -> ProgressOperation { try await base.save(session) }
    func synchronize() async throws {}
}
