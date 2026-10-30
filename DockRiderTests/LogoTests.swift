import SwiftUI
import XCTest
@testable import DockRider

/// Renders the logo and the opening animation's first and last moments, and checks what's drawn where:
/// the lime dachshund, its darker ear, the white bike wheels, the slate dock posts and the open dock in lime.
@MainActor
final class LogoTests: XCTestCase {
    private enum Paint { case lime, shade, white, slate, background, other }

    func testLogoMatchesTheAppIcon() throws {
        // Points on the app icon's grid, after the logo shrinks and centers the dog (WienerMark.placement).
        let image = try render(WienerMark(size: 100), width: 100)
        XCTAssertEqual(paint(image, x: 42.5, y: 48.7), .lime, "body")
        XCTAssertEqual(paint(image, x: 73, y: 40.3), .shade, "ear")
        XCTAssertEqual(paint(image, x: 13.8, y: 61.9), .white, "back wheel's rim")
        XCTAssertEqual(paint(image, x: 22.7, y: 61.9), .white, "back wheel's hub")
        XCTAssertEqual(paint(image, x: 71.1, y: 61.9), .white, "front wheel's rim")
        XCTAssertEqual(paint(image, x: 28, y: 64), .background, "between the spokes")
        XCTAssertEqual(paint(image, x: 8, y: 8), .background, "background")
    }

    func testOpeningEndsWithTheDogAtTheOpenDock() throws {
        let image = try render(LaunchScene(pose: LaunchScene.Pose(), width: 140), width: 140)
        XCTAssertEqual(paint(image, x: 40, y: 55), .lime, "the dog is in the scene")
        XCTAssertEqual(paint(image, x: 64.5, y: 69), .lime, "standing on its front leg")
        XCTAssertEqual(paint(image, x: 86, y: 45), .lime, "head up, snout forward")
        XCTAssertEqual(paint(image, x: 50, y: 72.5), .slate, "ground")
        XCTAssertEqual(paint(image, x: 105.5, y: 62), .slate, "dock post")
        XCTAssertEqual(paint(image, x: 113.5, y: 62), .lime, "the open dock's outline")
        XCTAssertEqual(paint(image, x: 117, y: 62), .background, "the open dock is empty once the glow fades")
    }

    func testOpeningStartsOffScreenThenSniffsAndLightsTheDock() throws {
        let start = try render(LaunchScene(pose: LaunchScene.Pose(walkedIn: false, dockUp: false), width: 140), width: 140)
        XCTAssertEqual(paint(start, x: 40, y: 55), .background, "the dog starts off-screen")
        XCTAssertEqual(paint(start, x: 105.5, y: 62), .background, "no dock yet")
        XCTAssertEqual(paint(start, x: 50, y: 72.5), .slate, "the ground is there from the start")

        let found = try render(LaunchScene(pose: LaunchScene.Pose(headDown: true, dockLit: true), width: 140), width: 140)
        XCTAssertEqual(paint(found, x: 86, y: 45), .background, "head lowered to the ground")
        XCTAssertEqual(paint(found, x: 117, y: 62), .lime, "the open dock lights up")
    }

    private func render(_ view: some View, width: CGFloat) throws -> CGImage {
        let renderer = ImageRenderer(content: view.background(Color.black))
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        XCTAssertEqual(CGFloat(image.width), width * 2, "rendered at the expected size")
        return image
    }

    /// What's drawn at (x, y) on the drawing's grid, where the grid is 100 points tall.
    private func paint(_ image: CGImage, x: CGFloat, y: CGFloat) -> Paint {
        let scale = CGFloat(image.height) / 100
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
        func near(_ cr: Int, _ cg: Int, _ cb: Int) -> Bool { abs(r - cr) < 25 && abs(g - cg) < 25 && abs(b - cb) < 25 }
        if r < 30, g < 30, b < 30 { return .background }
        if near(185, 242, 76) { return .lime }
        if near(134, 179, 58) { return .shade }
        if near(86, 97, 122) { return .slate }
        if r > 225, g > 225, b > 225 { return .white }
        return .other
    }
}
