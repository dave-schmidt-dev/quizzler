import SwiftUI
import UIKit
import XCTest
@testable import QuizzleriOS

/// Renders the approved motifs at their shipped sizes. The rendered frames are
/// attached for comparison with `docs/motifs/2026-10-12/frames`.
@MainActor
final class MotifRenderTests: XCTestCase {
    func testIconsDrawAtTwentyPointsInTheMutedInk() throws {
        for glyph in MotifIcon.Glyph.allCases {
            let bitmap = try Bitmap(MotifIcon(glyph: glyph), named: glyph.rawValue, in: self)
            XCTAssertEqual(bitmap.pointSize, CGSize(width: 20, height: 20), glyph.rawValue)
            XCTAssertGreaterThan(bitmap.share(of: QuizzlerTheme.textMuted), 0.05, "\(glyph.rawValue) drew no ink")
            XCTAssertEqual(bitmap.share(of: QuizzlerTheme.primaryCyan), 0, glyph.rawValue)
        }
    }

    func testIconsGrowWithDynamicType() throws {
        let icon = MotifIcon(glyph: .report)
        let regular = try Bitmap(icon, named: "report-regular", in: self)
        let largest = try Bitmap(icon.dynamicTypeSize(.accessibility3), named: "report-large", in: self)
        XCTAssertGreaterThan(largest.pointSize.width, regular.pointSize.width)
        XCTAssertEqual(largest.pointSize.width, largest.pointSize.height)
    }

    func testLoaderDrawsEverySampledFrame() throws {
        for size in CardShuffleMotion.Size.allCases {
            let rest = try frame(size, 0)
            XCTAssertEqual(rest.pointSize, CGSize(width: size.stage, height: size.stage))
            XCTAssertGreaterThan(rest.share(of: QuizzlerTheme.primaryCyan), 0.02, "\(size)")
            XCTAssertGreaterThan(rest.share(of: QuizzlerTheme.raisedCard), 0.1, "\(size)")
            // Mid-swap both cards are tinted, so compare whole frames there.
            for time in [250, 480, 570, 850, 1100] as [Double] {
                XCTAssertNotEqual(try frame(size, time).pixels, rest.pixels, "\(size) at \(time) ms")
            }
            XCTAssertEqual(try frame(size, 1600).pixels, rest.pixels, "\(size) does not settle")
        }
        // The answer notch belongs to the large card only.
        XCTAssertGreaterThan(try frame(.large, 0).share(of: QuizzlerTheme.answerNotch), 0.003)
        XCTAssertEqual(try frame(.mini, 0).share(of: QuizzlerTheme.answerNotch), 0)
    }

    func testReduceMotionHoldsTheRestingStack() throws {
        for size in CardShuffleMotion.Size.allCases {
            // Half a second in, a moving loader is far from its resting stack.
            func loader(reduced: Bool) throws -> Bitmap {
                try Bitmap(
                    CardShuffleView(size: size, started: Date(timeIntervalSinceNow: -0.48))
                        .environment(\._accessibilityReduceMotion, reduced),
                    named: "\(size)-reduced-\(reduced)", in: self
                )
            }
            let rest = try frame(size, 0).pixels
            XCTAssertEqual(try loader(reduced: true).pixels, rest, "\(size)")
            XCTAssertNotEqual(try loader(reduced: false).pixels, rest, "\(size) never moves")
        }
    }

    /// The motif replaced every spinner; the header sync badge keeps its symbol.
    func testNoIndeterminateSpinnerReturns() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("QuizzleriOS")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 20)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            XCTAssertNil(source.firstMatch(of: /\bProgressView\((?!value:)/), file.lastPathComponent)
            if file.lastPathComponent != "CoursesView.swift" {
                XCTAssertFalse(source.contains("arrow.triangle.2.circlepath"), file.lastPathComponent)
            }
        }
    }

    private func frame(_ size: CardShuffleMotion.Size, _ time: Double) throws -> Bitmap {
        try Bitmap(
            CardShuffleFrameView(size: size, milliseconds: time).frame(width: size.stage, height: size.stage),
            named: "shuffle-\(size)-\(Int(time))", in: self
        )
    }
}

/// The pixels of one rendered view.
@MainActor
struct Bitmap {
    static let scale: CGFloat = 3

    let pointSize: CGSize
    let pixels: [UInt8]

    /// Renders `view` and attaches the image to `test` as `name`.
    init(_ view: some View, named name: String, in test: XCTestCase) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = Self.scale
        let image = try XCTUnwrap(renderer.uiImage, "\(name) did not render")
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        test.add(attachment)

        let source = try XCTUnwrap(image.cgImage)
        pointSize = image.size
        var buffer = [UInt8](repeating: 0, count: source.width * source.height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &buffer, width: source.width, height: source.height, bitsPerComponent: 8,
            bytesPerRow: source.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(source, in: CGRect(x: 0, y: 0, width: source.width, height: source.height))
        pixels = buffer
    }

    /// The share of pixels that are fully opaque and `color`, within rounding.
    func share(of color: Color) -> Double {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        UIColor(color).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let wanted = [red, green, blue].map { Int(($0 * 255).rounded()) }
        let matches = stride(from: 0, to: pixels.count, by: 4).filter { start in
            pixels[start + 3] == 255 && (0..<3).allSatisfy { abs(Int(pixels[start + $0]) - wanted[$0]) <= 3 }
        }
        return Double(matches.count) / Double(pixels.count / 4)
    }
}
