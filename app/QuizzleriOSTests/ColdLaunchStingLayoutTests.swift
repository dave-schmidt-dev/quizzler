import XCTest
@testable import QuizzleriOS

@MainActor
final class ColdLaunchStingLayoutTests: XCTestCase {
    func testSettledLockupFitsEveryWindow() async throws {
        for size in [CGSize(width: 320, height: 568), CGSize(width: 393, height: 852), CGSize(width: 1180, height: 820)] {
            let screen = try await HostedScreen(ColdLaunchStingSurface(startSettled: true), size: size)
            defer { screen.close() }
            let sting = try await screen.require("launch.zero-delta-sting")
            XCTAssertEqual(sting.label, "Zero Delta launch")
            XCTAssertGreaterThan(sting.frame.width, 0)
            XCTAssertTrue(screen.bounds.contains(sting.frame), "\(sting.frame) at \(size)")
        }
    }
}
