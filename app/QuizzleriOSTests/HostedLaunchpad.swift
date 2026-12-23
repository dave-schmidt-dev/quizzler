import SwiftUI
import XCTest
@testable import QuizzleriOS
import QuizzlerKit

/// The real `LaunchpadView`, hosted headlessly over a synthetic pack, a
/// temporary progress file and default preferences.
@MainActor
final class HostedLaunchpad {
    let screen: HostedScreen
    private let directory: URL

    /// - Parameters:
    ///   - extraCourses: Course ids installed beside the synthetic one.
    ///   - cloudStatus: Scripts the sync outcome; `nil` keeps progress local.
    ///   - defaultSessionLength: The Settings default, as Settings stores it.
    init(
        questionCount: Int = 45,
        extraCourses: [String] = [],
        cloudStatus: UITestFixture.CloudStatusScript? = nil,
        defaultSessionLength: Int? = nil,
        size: CGSize = CGSize(width: 393, height: 852)
    ) async throws {
        Self.resetPreferences()
        if let defaultSessionLength {
            UserDefaults.standard.set(defaultSessionLength, forKey: StudySessionLength.key)
        }
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("hosted-launchpad-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = LocalProgressStore(fileURL: directory.appendingPathComponent("progress.json"))
        let repository: any LaunchpadProgressRepository = if let cloudStatus {
            CloudStatusFixtureProgressRepository(actorID: "hosted-test", store: store, script: cloudStatus)
        } else {
            ProgressRepository(actorID: "hosted-test", store: store)
        }
        let synthetic = SyntheticStudyPack.makeLoader(count: questionCount)
        screen = try await HostedScreen(
            LaunchpadView(
                repository: repository,
                catalog: StudyCatalogModel(
                    load: { Self.adding(extraCourses, to: synthetic()) },
                    selectionStore: SyntheticStudyPack.makeSelectionStore()
                ),
                sessionStore: ActiveSessionStore(fileURL: directory.appendingPathComponent("session.json"))
            ),
            size: size
        )
        try await screen.require("today-hero-start")
    }

    func close() {
        screen.close()
        Self.resetPreferences()
        try? FileManager.default.removeItem(at: directory)
    }

    /// Answers the question on screen. Option A is right in every synthetic
    /// question, so a wrong answer is option B.
    func answer(correctly: Bool = true) async throws {
        try await screen.tap(correctly ? "question-choice-0" : "question-choice-1")
        try await screen.require("question-verdict")
    }

    /// The "N of M" the pinned session header announces.
    func position() async throws -> (number: Int, count: Int) {
        let label = try await screen.require("session-position").label
        let match = try XCTUnwrap(
            label.firstMatch(of: /^Question (\d+) of (\d+) in this session$/),
            "unreadable session position: \(label)"
        )
        return (try XCTUnwrap(Int(match.1)), try XCTUnwrap(Int(match.2)))
    }

    /// Repeats the synthetic questions under each extra course id.
    private nonisolated static func adding(
        _ courses: [String],
        to loaded: (packs: [InstalledPack], failures: [PackLoadFailure], loadError: Error?)
    ) -> (packs: [InstalledPack], failures: [PackLoadFailure], loadError: Error?) {
        guard let questions = loaded.packs.first?.manifest.questions else { return loaded }
        do {
            let extra = try courses.map { course in
                InstalledPack(courseID: course, manifest: try PackManifest(
                    packID: "\(course)-core", subject: course, title: course, questions: questions
                ))
            }
            return (loaded.packs + extra, loaded.failures, loaded.loadError)
        } catch {
            return ([], [], error)
        }
    }

    private static func resetPreferences() {
        UITestFixture.resetIsolatedPreferencesAtLaunch(
            environment: [UITestFixture.resetPreferencesEnvironmentKey: UITestFixture.enabledValue],
            isRunningUnderXCTest: true
        )
    }
}
