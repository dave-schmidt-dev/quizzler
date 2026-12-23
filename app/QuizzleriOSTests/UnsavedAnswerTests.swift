import XCTest
import QuizzlerKit
@testable import QuizzleriOS

/// An answer counts from the moment it is given. Moving it from the unsaved
/// list into saved progress must not make it vanish, even for one screen update.
@MainActor
final class UnsavedAnswerTests: XCTestCase {
    func testAnAnswerStaysCountedWhileSavedProgressIsReadBack() async throws {
        let hold = MaximumLevelChangeGate()
        let model = try await readyModel(SlowReadbackRepository(hold: hold))
        model.recordAndSave(answer())
        await hold.waitUntilPaused()
        XCTAssertEqual(model.answered, 1, "the answer is in neither the unsaved list nor saved progress")
        XCTAssertEqual(model.unsavedAnswers.count, 1)

        await hold.release()
        try await settle(model) { $0.persistenceState == .local }
        XCTAssertEqual(model.answered, 1, "the answer was counted twice")
        XCTAssertTrue(model.unsavedAnswers.isEmpty)
    }

    /// The save itself worked, so a retry must not send the answer again.
    func testAFailedReadbackDoesNotQueueTheAnswerAgain() async throws {
        let repository = SlowReadbackRepository(hold: nil)
        let model = try await readyModel(repository)
        model.recordAndSave(answer())
        try await settle(model) { $0.persistenceState == .saveFailed }
        XCTAssertTrue(model.unsavedAnswers.isEmpty)

        model.saveCurrentSession()
        try await settle(model) { $0.persistenceState == .local }
        let saves = await repository.base.saveCallCount()
        XCTAssertEqual(saves, 1)
        XCTAssertEqual(model.answered, 1)
    }

    private func readyModel(_ repository: SlowReadbackRepository) async throws -> LaunchpadProgressModel {
        let model = LaunchpadProgressModel(repository: repository, diagnostics: nil)
        model.load()
        try await settle(model) { $0.isReadyForStudy }
        return model
    }

    private func answer() -> SessionAnswer {
        SessionAnswer(identity: SeededStudyData.questions[0].identity, correct: false)
    }

    private func settle(_ model: LaunchpadProgressModel, until ready: (LaunchpadProgressModel) -> Bool) async throws {
        for _ in 0..<200 where !ready(model) { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(ready(model), "stuck at \(model.persistenceState)")
    }
}

/// Reads normally until a save lands. The next read then waits on `hold`, or
/// fails once when there is none.
private actor SlowReadbackRepository: LaunchpadProgressRepository {
    nonisolated let syncMode: LaunchpadSyncMode = .local
    let base = ControlledProgressRepository()
    private let hold: MaximumLevelChangeGate?
    private var saved = false

    init(hold: MaximumLevelChangeGate?) { self.hold = hold }

    func save(_ session: SessionDetail) async throws -> ProgressOperation {
        saved = true
        return try await base.save(session)
    }

    func snapshot() async throws -> ProgressEnvelope {
        if saved {
            saved = false
            guard let hold else { throw ProgressRepositoryError.failed("test readback failure") }
            await hold.pause()
        }
        return try await base.snapshot()
    }

    func queueIssue(_ issue: QuestionIssue) async throws -> QuestionIssue { issue }
    func progressSnapshots() async -> AsyncStream<ProgressEnvelope> { AsyncStream { $0.finish() } }
    func synchronize() async throws {}
}
