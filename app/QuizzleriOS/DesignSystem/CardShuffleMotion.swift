import CoreGraphics

/// The approved card-shuffle loop as a pure function of time
/// (`docs/motifs/2026-10-12/approved.json`, `loading-card-shuffle`).
///
/// Each 1.6 s turn moves the front card out to the left, lets the other card
/// come forward, then tucks the first one behind. Turns alternate the cards,
/// so the loop repeats every 3.2 s.
enum CardShuffleMotion {
    enum Size: CaseIterable {
        /// The 64 pt form, for a wait that fills a screen.
        case large
        /// The 20 pt form, for a wait inside a row.
        case mini

        /// The side of the square stage the poses are measured in.
        var stage: CGFloat { self == .large ? 64 : 20 }
    }

    /// Where a card's center sits, and how it is scaled, tilted and dimmed.
    struct Pose: Equatable {
        var x: CGFloat
        var y: CGFloat
        var scale: CGFloat = 1
        /// Clockwise, in degrees.
        var rotation: CGFloat = 0
        /// The opacity of the surface color laid over the card.
        var dim: CGFloat = 0

        static func between(_ start: Pose, _ end: Pose, _ progress: CGFloat) -> Pose {
            func mix(_ key: KeyPath<Pose, CGFloat>) -> CGFloat {
                start[keyPath: key] + (end[keyPath: key] - start[keyPath: key]) * progress
            }
            return Pose(x: mix(\.x), y: mix(\.y), scale: mix(\.scale), rotation: mix(\.rotation), dim: mix(\.dim))
        }
    }

    enum Card { case first, second }

    /// One moment of the loop, ready to draw: `behind`, then `front`.
    struct Frame: Equatable {
        let frontCard: Card
        let front: Pose
        let behind: Pose
    }

    static let turn: Double = 1600
    static let depthSwap: Double = 570

    /// The frame `milliseconds` into the loop. Time 0 is the resting stack.
    static func frame(at milliseconds: Double, size: Size) -> Frame {
        let cycle = turn * 2
        let elapsed = (milliseconds.truncatingRemainder(dividingBy: cycle) + cycle)
            .truncatingRemainder(dividingBy: cycle)
        let isFirstTurn = elapsed < turn
        let phase = isFirstTurn ? elapsed : elapsed - turn

        let poses = Poses(size)
        let moving = phase < 700
            ? Pose.between(poses.front, poses.out, ramp(phase, 0, 500))
            : Pose.between(poses.out, poses.back, ramp(phase, 700, 1360))
        let other = Pose.between(poses.back, poses.front, ramp(phase, 640, 1060))

        let swapped = phase >= depthSwap
        return Frame(
            frontCard: isFirstTurn == swapped ? .second : .first,
            front: swapped ? other : moving,
            behind: swapped ? moving : other
        )
    }

    private struct Poses {
        let front: Pose
        let back: Pose
        let out: Pose

        init(_ size: Size) {
            switch size {
            case .large:
                front = Pose(x: 29.5, y: 35)
                back = Pose(x: 36.5, y: 28, scale: 0.92, rotation: 2, dim: 0.32)
                out = Pose(x: 15, y: 31, rotation: -2)
            case .mini:
                front = Pose(x: 9.1, y: 11)
                back = Pose(x: 13.6, y: 8, scale: 0.92, rotation: 2, dim: 0.32)
                out = Pose(x: 6.2, y: 9.6, rotation: -2)
            }
        }
    }

    /// Smoothstep from 0 at `start` to 1 at `end`.
    private static func ramp(_ phase: Double, _ start: Double, _ end: Double) -> CGFloat {
        let progress = min(max((phase - start) / (end - start), 0), 1)
        return progress * progress * (3 - 2 * progress)
    }
}
