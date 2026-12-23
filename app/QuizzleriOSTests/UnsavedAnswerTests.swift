import XCTest
import QuizzlerKit
@testable import QuizzleriOS

/// An answer counts once from the moment it is given, however its save goes,
/// and is sent to the repository once.
@MainActor
final class UnsavedAnswerTests: XCTestCase {
    func testAnAnswerStaysCountedWhileSavedProgressIsReadBack() async throws {
        let hold = MaximumLevelChangeGate()
        let repository = SlowReadbackRepository(hold: hold)
        let model = try await readyModel(repository)
        model.recordAndSave(answer(0))
        await hold.waitUntilPaused()
        XCTAssertEqual(model.answered, 1, "the answer is in neither the unsaved list nor saved progress")
        model.recordAndSave(answer(1))
        XCTAssertEqual(model.answered, 2)

        await hold.release()
        try await settle(model) { $0.persistenceState == .local }
        XCTAssertEqual(model.answered, 2)
        XCTAssertTrue(model.unsavedAnswers.isEmpty)
        let saves = await repository.savedAnswers
        XCTAssertEqual(saves.map(\.count), [1, 1], "each answer is saved once")
    }

    /// iCloud publishes its new state while the save is still being read back.
    func testAnUpdateDuringASaveNeitherDoublesNorLosesAnAnswer() async throws {
        let hold = MaximumLevelChangeGate()
        let repository = SlowReadbackRepository(hold: hold, syncMode: .cloudKit)
        let model = try await readyModel(repository)
        await repository.base.waitForSnapshotStream()
        model.recordAndSave(answer(0))
        await hold.waitUntilPaused()

        var published = AggregateSnapshot()
        published.answered = 1
        await repository.base.emitRemote(published)
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(10))
            XCTAssertEqual(model.answered, 1, "the answer was counted twice")
        }
        let readsBefore = await repository.base.snapshotCallCount()
        await hold.release()
        try await settle(model) { $0.persistenceState == .synced }
        XCTAssertEqual(model.answered, 1)
        XCTAssertTrue(model.unsavedAnswers.isEmpty)
        // The held read, one more for the update it missed, and the sync's own.
        let reads = await repository.base.snapshotCallCount()
        XCTAssertEqual(reads - readsBefore, 3, "the update that arrived meanwhile was not read")
    }

    func testAnUpdateAfterAFailedReadCountsTheAnswerOnce() async throws {
        let repository = SlowReadbackRepository(hold: nil, syncMode: .cloudKit)
        let model = try await readyModel(repository)
        await repository.base.waitForSnapshotStream()
        model.recordAndSave(answer(0))
        try await settle(model) { $0.persistenceState == .saveFailed }

        var published = AggregateSnapshot()
        published.answered = 1
        await repository.base.emitRemote(published)
        try await settle(model) { $0.unsavedAnswers.isEmpty }
        XCTAssertEqual(model.answered, 1)
    }

    func testAFailedReadKeepsTheCountAndDoesNotSaveAgain() async throws {
        let repository = SlowReadbackRepository(hold: nil)
        let model = try await readyModel(repository)
        model.recordAndSave(answer(0))
        try await settle(model) { $0.persistenceState == .saveFailed }
        XCTAssertEqual(model.answered, 1)

        model.saveCurrentSession()
        XCTAssertTrue(model.isReadyForStudy, "the retry took the learner out of study")
        try await settle(model) { $0.persistenceState == .local }
        XCTAssertEqual(model.answered, 1)
        XCTAssertTrue(model.unsavedAnswers.isEmpty)
        let saves = await repository.savedAnswers
        XCTAssertEqual(saves.map(\.count), [1])
    }

    func testAnAnswerGivenDuringAFailedReadIsStillSaved() async throws {
        let hold = MaximumLevelChangeGate()
        let repository = SlowReadbackRepository(hold: hold, failsAfterHold: true)
        let model = try await readyModel(repository)
        model.recordAndSave(answer(0))
        await hold.waitUntilPaused()
        model.recordAndSave(answer(1))
        await hold.release()
        try await settle(model) { $0.persistenceState == .local }
        XCTAssertEqual(model.answered, 2)
        let saves = await repository.savedAnswers
        XCTAssertEqual(saves.map { $0.map(\.identity) }, [[answer(0).identity], [answer(1).identity]])
    }

    private func readyModel(_ repository: SlowReadbackRepository) async throws -> LaunchpadProgressModel {
        let model = LaunchpadProgressModel(repository: repository, diagnostics: nil)
        model.load()
        try await settle(model) { $0.isReadyForStudy }
        return model
    }

    private func answer(_ index: Int) -> SessionAnswer {
        SessionAnswer(courseID: "course", packID: "pack", questionID: "q-\(index)", correct: false)
    }

    private func settle(_ model: LaunchpadProgressModel, until ready: (LaunchpadProgressModel) -> Bool) async throws {
        for _ in 0..<1000 where !ready(model) { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ready(model), "stuck at \(model.persistenceState)")
    }
}

/// Reads normally until the first save lands. The next read then waits on
/// `hold`, fails, or both.
private actor SlowReadbackRepository: LaunchpadProgressRepository {
    nonisolated let syncMode: LaunchpadSyncMode
    let base: ControlledProgressRepository
    private(set) var savedAnswers: [[SessionAnswer]] = []
    private let hold: MaximumLevelChangeGate?
    private let fails: Bool
    private var disturbed = false

    init(hold: MaximumLevelChangeGate?, failsAfterHold: Bool = false, syncMode: LaunchpadSyncMode = .local) {
        self.hold = hold
        self.syncMode = syncMode
        fails = hold == nil || failsAfterHold
        base = ControlledProgressRepository(syncMode: syncMode)
    }

    func save(_ session: SessionDetail) async throws -> ProgressOperation {
        savedAnswers.append(session.answers)
        return try await base.save(session)
    }

    func snapshot() async throws -> ProgressEnvelope {
        if !savedAnswers.isEmpty, !disturbed {
            disturbed = true
            await hold?.pause()
            if fails { throw ProgressRepositoryError.failed("test readback failure") }
        }
        return try await base.snapshot()
    }

    func queueIssue(_ issue: QuestionIssue) async throws -> QuestionIssue { issue }
    func progressSnapshots() async -> AsyncStream<ProgressEnvelope> { await base.progressSnapshots() }
    func synchronize() async throws { try await base.synchronize() }
}
