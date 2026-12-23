import XCTest
@testable import QuizzleriOS

/// The approved motion contract (`docs/motifs/2026-10-12/approved.json`),
/// checked at its own milestones.
final class CardShuffleMotionTests: XCTestCase {
    private typealias Motion = CardShuffleMotion

    func testEachMilestoneHasTheApprovedCardInFront() {
        let first: [Double] = [0, 250, 480, 569, 2170, 2200, 2450, 2700, 3050, 3199, 3200]
        let second: [Double] = [570, 600, 850, 1100, 1450, 1599, 1600, 1850, 2080, 2169]
        for size in Motion.Size.allCases {
            for time in first {
                XCTAssertEqual(Motion.frame(at: time, size: size).frontCard, .first, "\(size) at \(time) ms")
            }
            for time in second {
                XCTAssertEqual(Motion.frame(at: time, size: size).frontCard, .second, "\(size) at \(time) ms")
            }
        }
    }

    /// The rest poses, written out from the approved page.
    func testRestingStackMatchesTheApprovedPoses() {
        let large = Motion.frame(at: 0, size: .large)
        XCTAssertEqual(large.front, .init(x: 29.5, y: 35, scale: 1, rotation: 0, dim: 0))
        XCTAssertEqual(large.behind, .init(x: 36.5, y: 28, scale: 0.92, rotation: 2, dim: 0.32))

        // The approved SVG states its settled cards as matrices.
        let mini = Motion.frame(at: 0, size: .mini)
        assertMatrix(mini.front, [1, 0, 0, 1, 9.1, 11])
        assertMatrix(mini.behind, [0.91944, 0.03211, -0.03211, 0.91944, 13.6, 8])
        XCTAssertEqual(mini.behind.dim, 0.32)
    }

    func testPosesFollowTheApprovedPhases() {
        // Halfway through the 500 ms slide the front card is halfway out.
        let sliding = Motion.frame(at: 250, size: .large).front
        XCTAssertEqual(sliding.x, 22.25, accuracy: 0.001)
        XCTAssertEqual(sliding.y, 33, accuracy: 0.001)
        XCTAssertEqual(sliding.rotation, -1, accuracy: 0.001)
        // Halfway through 640-1060 the other card is halfway forward.
        let arriving = Motion.frame(at: 850, size: .large).front
        XCTAssertEqual(arriving.x, 33, accuracy: 0.001)
        XCTAssertEqual(arriving.dim, 0.16, accuracy: 0.001)
        // Halfway through 700-1360 the first card is halfway to the back.
        let tucking = Motion.frame(at: 1030, size: .large).behind
        XCTAssertEqual(tucking.x, 25.75, accuracy: 0.001)
        XCTAssertEqual(tucking.scale, 0.96, accuracy: 0.001)
    }

    func testTurnsAndLoopsJoinWithoutAJump() {
        for size in Motion.Size.allCases {
            let rest = Motion.frame(at: 0, size: size)
            for time in [1360, 1599, 1600, 2960, 3199, 3200, 32000] as [Double] {
                let frame = Motion.frame(at: time, size: size)
                assertClose(frame.front, rest.front, "\(size) front at \(time) ms")
                assertClose(frame.behind, rest.behind, "\(size) behind at \(time) ms")
            }
            XCTAssertEqual(Motion.frame(at: -400, size: size), Motion.frame(at: 2800, size: size))
        }
    }

    /// The cards trade depth only while they are far enough apart to read as
    /// two cards: 19 pt in the large stage, 6 pt in the small one.
    func testCardsAreApartWhenTheyTradeDepth() {
        for (size, distance) in [(Motion.Size.large, 19.0), (.mini, 6.0)] {
            for time in [570.0, 2170.0] {
                let frame = Motion.frame(at: time, size: size)
                XCTAssertGreaterThanOrEqual(
                    hypot(frame.front.x - frame.behind.x, frame.front.y - frame.behind.y), distance, "\(size)"
                )
            }
        }
    }

    func testBothCardsStayInsideTheStage() {
        // Half the card, plus half the stroke that the small artwork adds.
        let halves: [(Motion.Size, CGSize)] = [
            (.large, CGSize(width: 12, height: 16)), (.mini, CGSize(width: 5.125, height: 6.625))
        ]
        for (size, half) in halves {
            for time in stride(from: 0.0, to: 3200, by: 5) {
                let frame = Motion.frame(at: time, size: size)
                for pose in [frame.front, frame.behind] {
                    let angle = pose.rotation * .pi / 180
                    let reachX = pose.scale * (abs(cos(angle)) * half.width + abs(sin(angle)) * half.height)
                    let reachY = pose.scale * (abs(sin(angle)) * half.width + abs(cos(angle)) * half.height)
                    XCTAssertGreaterThanOrEqual(pose.x - reachX, 0, "\(size) at \(time) ms")
                    XCTAssertGreaterThanOrEqual(pose.y - reachY, 0, "\(size) at \(time) ms")
                    XCTAssertLessThanOrEqual(pose.x + reachX, size.stage, "\(size) at \(time) ms")
                    XCTAssertLessThanOrEqual(pose.y + reachY, size.stage, "\(size) at \(time) ms")
                }
            }
        }
    }

    private func assertMatrix(_ pose: Motion.Pose, _ expected: [CGFloat], line: UInt = #line) {
        let angle = pose.rotation * .pi / 180
        let actual = [
            pose.scale * cos(angle), pose.scale * sin(angle),
            -pose.scale * sin(angle), pose.scale * cos(angle), pose.x, pose.y
        ]
        for (left, right) in zip(actual, expected) {
            XCTAssertEqual(left, right, accuracy: 0.0001, line: line)
        }
    }

    private func assertClose(_ left: Motion.Pose, _ right: Motion.Pose, _ message: String) {
        for key in [\Motion.Pose.x, \.y, \.scale, \.rotation, \.dim] {
            XCTAssertEqual(left[keyPath: key], right[keyPath: key], accuracy: 0.001, message)
        }
    }
}
