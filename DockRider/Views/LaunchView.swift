import SwiftUI

extension Color {
    /// The logo's navy, also the launch screen's background (Assets.xcassets/BrandNavy).
    static let brandNavy = Color("BrandNavy")
}

/// Plays once when the app opens: the arrow drops into the open dock, the dock lights up, and the
/// name fades in. It sits over the app, lets taps through, and calls `onFinished`.
struct LaunchView: View {
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var arrowLanded = false
    @State private var dockLit = false
    @State private var showsName = false

    var body: some View {
        ZStack {
            Color.brandNavy.ignoresSafeArea()
            VStack(spacing: 18) {
                OpenDockMark(size: 132, arrowDrop: arrowLanded ? 0 : 1, slotFill: dockLit ? 1 : 0)
                Text("Dock Rider")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)
                    .opacity(showsName ? 1 : 0)
                    .offset(y: showsName ? 0 : 10)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task { await play() }
    }

    private func play() async {
        if reduceMotion {
            arrowLanded = true
            showsName = true
            try? await Task.sleep(for: .milliseconds(600))
        } else {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { arrowLanded = true }
            try? await Task.sleep(for: .milliseconds(300))
            withAnimation(.easeOut(duration: 0.12)) { dockLit = true }
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.easeOut(duration: 0.6)) { dockLit = false }
            withAnimation(.easeOut(duration: 0.35)) { showsName = true }
            try? await Task.sleep(for: .milliseconds(800))
        }
        onFinished()
    }
}

/// The logo: three dock posts with the middle one open, and an arrow pointing into it. Drawn on
/// the same 100-point grid as the app icon (Assets.xcassets/AppIcon) and scaled to `size`.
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
