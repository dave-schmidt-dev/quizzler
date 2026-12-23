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
        let repository = SlowReadbackRepository(failures: 1, syncMode: .cloudKit)
        let model = try await readyModel(repository)
        await repository.base.waitForSnapshotStream()
        model.recordAndSave(answer(0))
        try await settle(model) { $0.persistenceState == .saveFailed }

        var published = AggregateSnapshot()
        published.answered = 1
        await repository.base.emitRemote(published)
        try await settle(model) { $0.persistenceState == .synced }
        XCTAssertTrue(model.unsavedAnswers.isEmpty)
        XCTAssertEqual(model.answered, 1)
    }

    func testAFailedReadKeepsTheCountAndDoesNotSaveAgain() async throws {
        let repository = SlowReadbackRepository(failures: 1)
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
        let repository = SlowReadbackRepository(hold: hold, failures: 1)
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

    func testAnAnswerGivenDuringARetriedReadThatFailsAgainIsStillSaved() async throws {
        let hold = MaximumLevelChangeGate()
        let repository = SlowReadbackRepository(hold: hold, failures: 2)
        let model = try await readyModel(repository)
        await hold.release()
        model.recordAndSave(answer(0))
        try await settle(model) { $0.persistenceState == .saveFailed }
        // The save starts on the main actor, so this answer lands during it.
        model.saveCurrentSession()
        model.recordAndSave(answer(1))
        try await settle(model) { $0.persistenceState == .local }
        XCTAssertEqual(model.answered, 2)
        let saves = await repository.savedAnswers
        XCTAssertEqual(saves.map(\.count), [1, 1])
    }

    func testAnAnswerGivenDuringALevelChangeIsSavedAfterIt() async throws {
        let gate = MaximumLevelChangeGate()
        let repository = ControlledProgressRepository(maximumLevelChangeGate: gate)
        let model = LaunchpadProgressModel(repository: repository, diagnostics: nil)
        model.load()
        try await settle(model) { $0.isReadyForStudy }
        model.setMaximumLeitnerLevel(3)
        await gate.waitUntilPaused()
        model.recordAndSave(answer(0))
        XCTAssertEqual(model.answered, 1)
        // Long enough for a save that did not wait to reach the repository.
        try await Task.sleep(for: .milliseconds(100))
        let savesDuringChange = await repository.saveCallCount()
        XCTAssertEqual(savesDuringChange, 0, "the save overlapped the level change")
        await gate.release()
        try await settle(model) { $0.unsavedAnswers.isEmpty && $0.persistenceState == .local }
        XCTAssertEqual(model.answered, 1)
        XCTAssertEqual(model.maximumLeitnerLevel, 3)
        let saves = await repository.saveCallCount()
        XCTAssertEqual(saves, 1)
    }

    /// The answer is safe on this device even when iCloud refuses the account.
    func testAnAnswerGivenDuringASyncIsSavedWhenTheAccountChanged() async throws {
        let repository = AccountChangeRepository()
        let model = LaunchpadProgressModel(repository: repository, diagnostics: nil)
        model.load()
        try await settle(model) { $0.persistenceState == .synced }

        let hold = await repository.changeAccountDuringNextSync()
        model.synchronizeOnForeground()
        await hold.waitUntilPaused()
        model.recordAndSave(answer(0))
        await hold.release()
        try await settle(model) { $0.unsavedAnswers.isEmpty && $0.persistenceState == .accountChanged }
        XCTAssertEqual(model.answered, 1)
        let saves = await repository.base.saveCallCount()
        XCTAssertEqual(saves, 1)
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
/// `hold`, and the next `failures` reads fail.
private actor SlowReadbackRepository: LaunchpadProgressRepository {
    nonisolated let syncMode: LaunchpadSyncMode
    let base: ControlledProgressRepository
    private(set) var savedAnswers: [[SessionAnswer]] = []
    private let hold: MaximumLevelChangeGate?
    private var failures: Int

    init(hold: MaximumLevelChangeGate? = nil, failures: Int = 0, syncMode: LaunchpadSyncMode = .local) {
        self.hold = hold
        self.syncMode = syncMode
        self.failures = failures
        base = ControlledProgressRepository(syncMode: syncMode)
    }

    func save(_ session: SessionDetail) async throws -> ProgressOperation {
        savedAnswers.append(session.answers)
        return try await base.save(session)
    }

    func snapshot() async throws -> ProgressEnvelope {
        if !savedAnswers.isEmpty {
            await hold?.pause()
            if failures > 0 {
                failures -= 1
                throw ProgressRepositoryError.failed("test readback failure")
            }
        }
        return try await base.snapshot()
    }

    func queueIssue(_ issue: QuestionIssue) async throws -> QuestionIssue { issue }
    func progressSnapshots() async -> AsyncStream<ProgressEnvelope> { await base.progressSnapshots() }
    func synchronize() async throws { try await base.synchronize() }
}

/// Syncs normally until told otherwise. Every sync then waits on the returned
/// gate the first time, and fails because the iCloud account changed.
private actor AccountChangeRepository: LaunchpadProgressRepository {
    nonisolated let syncMode: LaunchpadSyncMode = .cloudKit
    let base = ControlledProgressRepository(syncMode: .cloudKit)
    private var hold: MaximumLevelChangeGate?

    func changeAccountDuringNextSync() -> MaximumLevelChangeGate {
        let gate = MaximumLevelChangeGate()
        hold = gate
        return gate
    }

    func synchronize() async throws {
        guard let hold else { return }
        await hold.pause()
        throw CloudProgressRepositoryError.accountIsolationRequired
    }

    func snapshot() async throws -> ProgressEnvelope { try await base.snapshot() }
    func save(_ session: SessionDetail) async throws -> ProgressOperation { try await base.save(session) }
    func queueIssue(_ issue: QuestionIssue) async throws -> QuestionIssue { issue }
    func progressSnapshots() async -> AsyncStream<ProgressEnvelope> { await base.progressSnapshots() }
}
