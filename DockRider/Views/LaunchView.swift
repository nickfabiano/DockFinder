import SwiftUI

extension Color {
    /// The logo's orange, also the launch screen's background (Assets.xcassets/BrandOrange).
    static let brandOrange = Color("BrandOrange")
}

/// Plays once when the app opens: the wheel's arrow draws itself, its head pops in, the wheel
/// turns, and the name fades in. It sits over the app, lets taps through, and calls `onFinished`.
struct LaunchView: View {
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drawn: CGFloat = 0
    @State private var headScale: CGFloat = 0
    @State private var turn: Double = 0
    @State private var showsName = false

    var body: some View {
        ZStack {
            Color.brandOrange.ignoresSafeArea()
            VStack(spacing: 18) {
                RerouteWheelMark(size: 132, drawn: drawn, headScale: headScale)
                    .rotationEffect(.degrees(turn), anchor: RerouteWheelMark.hub)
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
            drawn = 1
            headScale = 1
            showsName = true
            try? await Task.sleep(for: .milliseconds(600))
        } else {
            withAnimation(.easeOut(duration: 0.55)) { drawn = 1 }
            try? await Task.sleep(for: .milliseconds(450))
            withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { headScale = 1 }
            withAnimation(.easeInOut(duration: 0.7).delay(0.05)) { turn = 360 }
            try? await Task.sleep(for: .milliseconds(150))
            withAnimation(.easeOut(duration: 0.35)) { showsName = true }
            try? await Task.sleep(for: .milliseconds(700))
        }
        onFinished()
    }
}

/// The logo: a bike wheel whose rim is a turning arrow. Drawn on the same 100-point grid as the
/// app icon (Assets.xcassets/AppIcon) and scaled to `size`.
struct RerouteWheelMark: View {
    static let hub = UnitPoint(x: 0.5, y: 0.52)

    var size: CGFloat
    /// How much of the rim is drawn, from 0 to 1.
    var drawn: CGFloat = 1
    /// The arrowhead's scale, from 0 to 1.
    var headScale: CGFloat = 1
    var color: Color = .white

    var body: some View {
        let unit = size / 100
        ZStack {
            WheelRim()
                .trim(from: 0, to: drawn)
                .stroke(color, style: StrokeStyle(lineWidth: 7 * unit, lineCap: .round, lineJoin: .round))
            ArrowHead()
                .fill(color)
                .overlay(ArrowHead().stroke(color, style: StrokeStyle(lineWidth: 2 * unit, lineJoin: .round)))
                .scaleEffect(headScale, anchor: UnitPoint(x: WheelRim.end.x / 100, y: WheelRim.end.y / 100))
            WheelSpokes()
                .stroke(color, style: StrokeStyle(lineWidth: 2.2 * unit, lineCap: .round))
            Circle()
                .fill(color)
                .frame(width: 9 * unit, height: 9 * unit)
                .position(x: 50 * unit, y: 52 * unit)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// The rim: 300° of a circle around the hub, leaving a gap at the top for the arrowhead.
/// Angles are degrees clockwise from 3 o'clock, as in the icon's artwork.
private struct WheelRim: Shape {
    static let center = CGPoint(x: 50, y: 52)
    static let radius: CGFloat = 24
    static let startAngle = -50.0
    static let endAngle = 250.0
    static var end: CGPoint { point(at: endAngle) }

    static func point(at degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(x: center.x + radius * CGFloat(cos(radians)), y: center.y + radius * CGFloat(sin(radians)))
    }

    func path(in rect: CGRect) -> Path {
        // Plotted point by point, so the arc can't flip direction the way addArc(clockwise:) can.
        let points = stride(from: Self.startAngle, through: Self.endAngle, by: 2).map { rect.grid(Self.point(at: $0)) }
        var path = Path()
        path.addLines(points)
        return path
    }
}

/// The arrowhead at the rim's end, pointing clockwise across the gap.
private struct ArrowHead: Shape {
    func path(in rect: CGRect) -> Path {
        let end = WheelRim.end
        let radians = WheelRim.endAngle * .pi / 180
        let forward = CGPoint(x: -CGFloat(sin(radians)), y: CGFloat(cos(radians)))
        let across = CGPoint(x: CGFloat(cos(radians)), y: CGFloat(sin(radians)))
        var path = Path()
        path.addLines([
            rect.grid(CGPoint(x: end.x + 9 * forward.x, y: end.y + 9 * forward.y)),
            rect.grid(CGPoint(x: end.x - 7 * across.x, y: end.y - 7 * across.y)),
            rect.grid(CGPoint(x: end.x + 7 * across.x, y: end.y + 7 * across.y)),
        ])
        path.closeSubpath()
        return path
    }
}

/// Six spokes from the hub, stopping short of the rim.
private struct WheelSpokes: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for degrees in stride(from: 90.0, to: 450.0, by: 60) {
            let radians = degrees * .pi / 180
            path.move(to: rect.grid(WheelRim.center))
            path.addLine(to: rect.grid(CGPoint(x: WheelRim.center.x + 18.5 * CGFloat(cos(radians)),
                                               y: WheelRim.center.y + 18.5 * CGFloat(sin(radians)))))
        }
        return path
    }
}

private extension CGRect {
    /// A point on the logo's 100-point grid, placed in this rect.
    func grid(_ point: CGPoint) -> CGPoint {
        CGPoint(x: minX + point.x * width / 100, y: minY + point.y * height / 100)
    }
}
