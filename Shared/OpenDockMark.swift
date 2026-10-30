import SwiftUI

/// The logo: three dock posts with the middle one open, and an arrow pointing into it. Drawn on
/// the same 100-point grid as the app icon (DockRider/Assets.xcassets/AppIcon) and scaled to `size`.
/// Shared by the opening animation and the Lock Screen and Dynamic Island (DockRiderWidgets).
struct OpenDockMark: View {
    static let lime = Color(red: 185 / 255, green: 242 / 255, blue: 76 / 255)
    static let post = Color(red: 86 / 255, green: 97 / 255, blue: 122 / 255)

    var size: CGFloat
    /// How far the arrow is lifted out of place, from 0 (in place) to 1 (lifted and hidden).
    var arrowDrop: CGFloat = 0
    /// How much the open dock is filled in, from 0 (outline only) to 1 (lit).
    var slotFill: Double = 0

    var body: some View {
        let unit = size / 100
        ZStack {
            GridRoundedRect(x: 20, y: 44, width: 13, height: 34, radius: 6.5).fill(Self.post)
            GridRoundedRect(x: 67, y: 44, width: 13, height: 34, radius: 6.5).fill(Self.post)
            GridRoundedRect(x: 16, y: 80, width: 68, height: 5, radius: 2.5).fill(Self.post)
            GridRoundedRect.openDock.fill(Self.lime).opacity(slotFill)
            GridRoundedRect.openDock.stroke(Self.lime, lineWidth: 3.6 * unit)
            Chevron()
                .stroke(Self.lime, style: StrokeStyle(lineWidth: 6 * unit, lineCap: .round, lineJoin: .round))
                .offset(y: -36 * unit * arrowDrop)
                .opacity(Double(1 - arrowDrop))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// A rounded rectangle placed on the logo's 100-point grid.
private struct GridRoundedRect: Shape {
    static let openDock = GridRoundedRect(x: 43.5, y: 44, width: 13, height: 34, radius: 6.5)

    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 100
        return Path(roundedRect: CGRect(x: rect.minX + x * scale, y: rect.minY + y * scale,
                                        width: width * scale, height: height * scale),
                    cornerRadius: radius * scale, style: .circular)
    }
}

/// The arrow: a chevron pointing down into the open dock.
private struct Chevron: Shape {
    func path(in rect: CGRect) -> Path {
        let scale = rect.width / 100
        let points: [(CGFloat, CGFloat)] = [(39, 20), (50, 31), (61, 20)]
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.0 * scale, y: rect.minY + $0.1 * scale) })
        return path
    }
}
