import SwiftUI

/// The owner-approved 20 pt motif glyphs (`docs/motifs/2026-10-12`). They are
/// single-ink templates, always muted, and decorative: the control that hosts
/// one carries the accessibility label.
struct MotifIcon: View {
    enum Glyph: String, CaseIterable {
        /// Trails a row that starts or continues work.
        case continueForward = "MotifContinue"
        /// Reports the question on screen.
        case report = "MotifReport"
    }

    let glyph: Glyph
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 20

    var body: some View {
        Image(glyph.rawValue)
            .resizable()
            .frame(width: side, height: side)
            .foregroundStyle(QuizzlerTheme.textMuted)
            .accessibilityHidden(true)
    }
}
