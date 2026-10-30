import SwiftUI
import XCTest
@testable import DockRider

/// Renders the logo the opening animation draws and checks it matches the app icon's artwork:
/// rim, hub and gap where the icon has them, and the rim drawing itself clockwise from the gap.
@MainActor
final class LogoTests: XCTestCase {
    func testFullLogoHasRimHubAndGap() throws {
        let image = try render(drawn: 1)
        XCTAssertTrue(isWhite(image, x: 50, y: 52), "hub")
        XCTAssertTrue(isWhite(image, x: 74, y: 52), "rim at 3 o'clock")
        XCTAssertTrue(isWhite(image, x: 50, y: 76), "rim at 6 o'clock")
        XCTAssertTrue(isWhite(image, x: 26, y: 52), "rim at 9 o'clock")
        XCTAssertFalse(isWhite(image, x: 58, y: 29), "gap at the top, between the arrowhead and the rim's start")
        XCTAssertFalse(isWhite(image, x: 8, y: 8), "background")
    }

    func testRimDrawsClockwiseFromTheGap() throws {
        // Half of the 300° rim runs from just right of the gap, down the right side, to the bottom.
        let image = try render(drawn: 0.5)
        XCTAssertTrue(isWhite(image, x: 74, y: 52), "the right side is drawn first")
        XCTAssertFalse(isWhite(image, x: 26, y: 52), "the left side isn't drawn yet")
    }

    private func render(drawn: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(content: RerouteWheelMark(size: 100, drawn: drawn).background(Color.black))
        renderer.scale = 2
        return try XCTUnwrap(renderer.cgImage)
    }

    /// Whether the pixel at (x, y) on the logo's 100-point grid is white rather than background.
    private func isWhite(_ image: CGImage, x: CGFloat, y: CGFloat) -> Bool {
        let scale = CGFloat(image.width) / 100
        var pixel = [UInt8](repeating: 0, count: 4)
        pixel.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            // Shift the image so the wanted pixel lands on the one-pixel context, whose origin is bottom-left.
            let height = CGFloat(image.height)
            context.draw(image, in: CGRect(x: -x * scale, y: y * scale + 1 - height, width: CGFloat(image.width), height: height))
        }
        return pixel[0] > 200 && pixel[1] > 200 && pixel[2] > 200
    }
}
