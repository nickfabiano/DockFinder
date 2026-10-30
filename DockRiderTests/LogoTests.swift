import SwiftUI
import XCTest
@testable import DockRider

/// Renders the logo the opening animation draws and checks it matches the app icon's artwork:
/// grey docks, the open one outlined in lime, and the arrow above it.
@MainActor
final class LogoTests: XCTestCase {
    private enum Paint { case lime, post, background, other }

    func testLogoMatchesTheAppIcon() throws {
        let image = try render(OpenDockMark(size: 100))
        XCTAssertEqual(paint(image, x: 26.5, y: 61), .post, "left dock")
        XCTAssertEqual(paint(image, x: 73.5, y: 61), .post, "right dock")
        XCTAssertEqual(paint(image, x: 50, y: 82.5), .post, "base")
        XCTAssertEqual(paint(image, x: 43.5, y: 61), .lime, "open dock's outline")
        XCTAssertEqual(paint(image, x: 50, y: 61), .background, "open dock is empty")
        XCTAssertEqual(paint(image, x: 50, y: 30), .lime, "arrow")
        XCTAssertEqual(paint(image, x: 8, y: 8), .background, "background")
    }

    func testArrowStartsLiftedAndTheDockLightsUp() throws {
        let image = try render(OpenDockMark(size: 100, arrowDrop: 1, slotFill: 1))
        XCTAssertEqual(paint(image, x: 50, y: 30), .background, "arrow is lifted out of place and hidden")
        XCTAssertEqual(paint(image, x: 50, y: 61), .lime, "open dock is lit")
    }

    private func render(_ mark: OpenDockMark) throws -> CGImage {
        let renderer = ImageRenderer(content: mark.background(Color.black))
        renderer.scale = 2
        return try XCTUnwrap(renderer.cgImage)
    }

    /// What's drawn at (x, y) on the logo's 100-point grid.
    private func paint(_ image: CGImage, x: CGFloat, y: CGFloat) -> Paint {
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
        let (r, g, b) = (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
        if r < 30, g < 30, b < 30 { return .background }
        if abs(r - 185) < 25, abs(g - 242) < 25, abs(b - 76) < 25 { return .lime }
        if abs(r - 86) < 25, abs(g - 97) < 25, abs(b - 122) < 25 { return .post }
        return .other
    }
}
