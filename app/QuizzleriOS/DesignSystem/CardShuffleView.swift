import SwiftUI

/// The approved loading motif: two question cards trading places. It runs only
/// while its host shows it, and holds the resting stack under Reduce Motion.
struct CardShuffleView: View {
    private let size: CardShuffleMotion.Size
    private let label: String?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @ScaledMetric(relativeTo: .body) private var miniSide: CGFloat = 20
    @State private var started: Date

    /// - Parameters:
    ///   - label: What VoiceOver says. Leave it out where the host already
    ///     names the wait.
    ///   - started: When the loop began, for a test that needs a later frame.
    init(size: CardShuffleMotion.Size, label: String? = nil, started: Date = Date()) {
        self.size = size
        self.label = label
        _started = State(initialValue: started)
    }

    var body: some View {
        Group {
            if reduceMotion {
                CardShuffleFrameView(size: size, milliseconds: 0)
            } else {
                TimelineView(.animation(paused: scenePhase == .background)) { context in
                    CardShuffleFrameView(
                        size: size,
                        milliseconds: context.date.timeIntervalSince(started) * 1000
                    )
                }
            }
        }
        .frame(width: side, height: side)
        .accessibilityElement()
        .accessibilityLabel(label ?? "")
        .accessibilityHidden(label == nil)
    }

    private var side: CGFloat { size == .large ? size.stage : miniSide }
}

/// A wait inside a row: the 20 pt motif beside what is happening. The caller
/// sets the font.
struct LoadingRow: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            CardShuffleView(size: .mini)
            Text(text)
        }
        .foregroundStyle(QuizzlerTheme.textMuted)
        .accessibilityElement(children: .combine)
    }
}

/// One still frame of the motif.
struct CardShuffleFrameView: View {
    let size: CardShuffleMotion.Size
    let milliseconds: Double

    var body: some View {
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / size.stage, y: canvas.height / size.stage)
            let frame = CardShuffleMotion.frame(at: milliseconds, size: size)
            draw(frame.behind, isFront: false, in: context)
            draw(frame.front, isFront: true, in: context)
        }
    }

    private func draw(_ pose: CardShuffleMotion.Pose, isFront: Bool, in context: GraphicsContext) {
        var card = context
        card.translateBy(x: pose.x, y: pose.y)
        card.rotate(by: .degrees(pose.rotation))
        card.scaleBy(x: pose.scale, y: pose.scale)
        switch size {
        case .large: drawLarge(in: card, isFront: isFront, dim: pose.dim)
        case .mini: drawMini(in: card, dim: pose.dim)
        }
    }

    private func drawLarge(in card: GraphicsContext, isFront: Bool, dim: CGFloat) {
        let outline = Path(roundedRect: CGRect(x: -12, y: -16, width: 24, height: 32), cornerRadius: 6)
        var shadowed = card
        shadowed.addFilter(.shadow(
            color: .black.opacity(isFront ? 0.26 : 0.16),
            radius: isFront ? 3.5 : 2,
            y: isFront ? 4 : 2
        ))
        shadowed.fill(outline, with: .color(QuizzlerTheme.raisedCard))

        let inner = Path(roundedRect: CGRect(x: -11, y: -15, width: 22, height: 30), cornerRadius: 5)
        var face = card
        face.clip(to: inner)
        face.fill(Path(CGRect(x: -7, y: 7, width: 13, height: 1)), with: .color(QuizzlerTheme.border))
        face.fill(Path { path in
            path.move(to: CGPoint(x: 3, y: 7))
            path.addLine(to: CGPoint(x: 11, y: 7))
            path.addLine(to: CGPoint(x: 11, y: 15))
        }, with: .color(QuizzlerTheme.answerNotch))

        card.draw(
            Text(verbatim: "?").font(.system(size: 16, weight: .bold)).foregroundStyle(QuizzlerTheme.primaryCyan),
            at: CGPoint(x: -7, y: -4),
            anchor: .leading
        )
        card.stroke(
            Path(roundedRect: CGRect(x: -11.5, y: -15.5, width: 23, height: 31), cornerRadius: 5.5),
            with: .color(isFront ? QuizzlerTheme.primaryCyan : QuizzlerTheme.border),
            lineWidth: 1
        )
        if dim > 0 { card.fill(outline, with: .color(QuizzlerTheme.elevatedCard.opacity(dim))) }
    }

    private func drawMini(in card: GraphicsContext, dim: CGFloat) {
        let ink = GraphicsContext.Shading.color(QuizzlerTheme.primaryCyan)
        let line = StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round)
        card.fill(Self.miniBody, with: .color(QuizzlerTheme.raisedCard))
        card.stroke(Self.miniBody, with: ink, style: line)
        card.stroke(Self.miniGlyph, with: ink, style: line)
        card.fill(Path(ellipseIn: CGRect(x: -1.5, y: 3.1, width: 0.6, height: 0.6)), with: ink)

        guard dim > 0 else { return }
        // One layer, so the overlay's fill and stroke do not add up twice.
        var overlay = card
        overlay.opacity = dim
        overlay.drawLayer { layer in
            layer.fill(Self.miniBody, with: .color(QuizzlerTheme.elevatedCard))
            layer.stroke(Self.miniBody, with: .color(QuizzlerTheme.elevatedCard), style: line)
        }
    }

    /// The approved artwork's card with its cut corner.
    private static let miniBody = Path { path in
        path.move(to: CGPoint(x: -4.5, y: -6))
        path.addLine(to: CGPoint(x: 2, y: -6))
        path.addLine(to: CGPoint(x: 4.5, y: -3.5))
        path.addLine(to: CGPoint(x: 4.5, y: 6))
        path.addLine(to: CGPoint(x: -4.5, y: 6))
        path.closeSubpath()
    }

    /// The approved artwork's question mark and answer rule. The arc is the
    /// SVG's `a1.7 1.7 0 1 1 3 1.1`, given by its center.
    private static let miniGlyph = Path { path in
        path.addArc(
            center: CGPoint(x: -1.1, y: -2.195), radius: 1.7,
            startAngle: .degrees(180.2), endAngle: .degrees(400.1), clockwise: false
        )
        path.addCurve(
            to: CGPoint(x: -1.2, y: 1.1),
            control1: CGPoint(x: -0.6, y: -0.5), control2: CGPoint(x: -1.2, y: -0.1)
        )
        path.move(to: CGPoint(x: 0.8, y: 3.4))
        path.addLine(to: CGPoint(x: 3.2, y: 3.4))
    }
}
