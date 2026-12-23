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
}

/// The pixels of one rendered view.
@MainActor
struct Bitmap {
    static let scale: CGFloat = 3

    let pointSize: CGSize
    private let pixels: [UInt8]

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
