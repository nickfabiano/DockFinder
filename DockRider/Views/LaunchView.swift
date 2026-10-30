import SwiftUI

extension Color {
    /// The logo's navy, also the launch screen's background (Assets.xcassets/BrandNavy).
    static let brandNavy = Color("BrandNavy")
}

/// Plays once when the app opens: the dachshund walks in from off-screen, sniffs the ground, and an
/// open dock rises in front of it and lights up. Then the name fades in. It sits over the app, lets
/// taps through, and calls `onFinished`.
struct LaunchView: View {
    var onFinished: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // One state per moving part, so each animates on its own timing.
    @State private var walkedIn = false
    @State private var stride: Double = -1
    @State private var headDown = false
    @State private var sniffing = false
    @State private var dockUp = false
    @State private var dockLit = false
    @State private var wag: Double = 0
    @State private var showsName = false

    var body: some View {
        ZStack {
            Color.brandNavy.ignoresSafeArea()
            VStack(spacing: 18) {
                LaunchScene(pose: LaunchScene.Pose(walkedIn: walkedIn, stride: stride, headDown: headDown, sniffing: sniffing,
                                                   dockUp: dockUp, dockLit: dockLit, wag: wag),
                            width: 300)
                Text("Dock Finder")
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
            // The last frame, held still.
            walkedIn = true
            stride = 0
            dockUp = true
            showsName = true
            try? await Task.sleep(for: .milliseconds(900))
            onFinished()
            return
        }
        // Walk in from off-screen, legs striding.
        withAnimation(.easeOut(duration: 0.9)) { walkedIn = true }
        withAnimation(.easeInOut(duration: 0.15).repeatCount(6, autoreverses: true)) { stride = 1 }
        try? await Task.sleep(for: .milliseconds(900))
        withAnimation(.easeOut(duration: 0.12)) { stride = 0 }
        // Nose to the ground, two sniffs.
        withAnimation(.easeInOut(duration: 0.25)) { headDown = true }
        try? await Task.sleep(for: .milliseconds(250))
        for _ in 0..<2 {
            withAnimation(.easeOut(duration: 0.1)) { sniffing = true }
            try? await Task.sleep(for: .milliseconds(120))
            withAnimation(.easeIn(duration: 0.1)) { sniffing = false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        // The dock rises and its open slot lights up; the dog looks up and wags.
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { dockUp = true }
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeOut(duration: 0.12)) { dockLit = true }
        withAnimation(.easeInOut(duration: 0.25)) { headDown = false }
        withAnimation(.easeInOut(duration: 0.1).repeatCount(4, autoreverses: true)) { wag = 1 }
        withAnimation(.easeOut(duration: 0.35)) { showsName = true }
        try? await Task.sleep(for: .milliseconds(400))
        withAnimation(.easeOut(duration: 0.5)) { dockLit = false }
        withAnimation(.easeOut(duration: 0.15)) { wag = 0 }
        try? await Task.sleep(for: .milliseconds(450))
        onFinished()
    }
}

/// One moment of the opening animation on a grid 140 points wide and 100 tall: the dachshund
/// (Dachshund's outlines), the ground, and the dock in front of it.
struct LaunchScene: View {
    struct Pose: Equatable {
        /// False while the dog is still off-screen to the left.
        var walkedIn = true
        /// How far the legs swing, from -1 to 1. 0 is standing.
        var stride: Double = 0
        var headDown = false
        var sniffing = false
        var dockUp = true
        var dockLit = false
        /// How far the tail swings, from -1 to 1.
        var wag: Double = 0
    }

    static let gridWidth: CGFloat = 140
    static let posts = [CGRect(x: 102, y: 53, width: 7, height: 19), CGRect(x: 113.5, y: 53, width: 7, height: 19),
                        CGRect(x: 125, y: 53, width: 7, height: 19)]

    var pose: Pose
    var width: CGFloat

    var body: some View {
        let height = width * 100 / Self.gridWidth
        let unit = height / 100
        ZStack {
            GridShape(outline: Path(CGRect(x: 0, y: Dachshund.ground, width: Self.gridWidth, height: 1)))
                .fill(Dachshund.slate)
            dog(unit: unit)
                .offset(x: pose.walkedIn ? 0 : -width)
            GridShape(outline: Self.sniffMarks)
                .stroke(.white, style: StrokeStyle(lineWidth: 1.1 * unit, lineCap: .round))
                .opacity(pose.sniffing ? 1 : 0)
            dock(unit: unit)
                .scaleEffect(x: 1, y: pose.dockUp ? 1 : 0.001, anchor: anchor(CGPoint(x: 117, y: Dachshund.ground)))
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
    }

    private func dog(unit: CGFloat) -> some View {
        let swing = 13 * pose.stride
        return ZStack {
            // The far legs sit a little behind the near ones and swing the other way.
            part(Dachshund.frontLeg, Dachshund.shade)
                .rotationEffect(.degrees(-swing), anchor: anchor(Dachshund.frontLegTop))
                .offset(x: -4 * unit)
            part(Dachshund.hindLeg, Dachshund.shade)
                .rotationEffect(.degrees(swing), anchor: anchor(Dachshund.hindLegTop))
                .offset(x: 4 * unit)
            part(Dachshund.tail, Dachshund.lime)
                .rotationEffect(.degrees(-16 * pose.wag), anchor: anchor(Dachshund.tailRoot))
            part(Dachshund.body, Dachshund.lime)
            part(Dachshund.hindLeg, Dachshund.lime)
                .rotationEffect(.degrees(-swing), anchor: anchor(Dachshund.hindLegTop))
            part(Dachshund.frontLeg, Dachshund.lime)
                .rotationEffect(.degrees(swing), anchor: anchor(Dachshund.frontLegTop))
            ZStack {
                part(Dachshund.head, Dachshund.lime)
                part(Dachshund.ear, Dachshund.shade)
                part(Dachshund.eyeAndNose, Dachshund.navy)
            }
            .rotationEffect(.degrees(pose.headDown ? 42 : 0), anchor: anchor(Dachshund.neck))
        }
    }

    /// Three dock posts on the ground; the middle one is the open dock, outlined in lime and lit when found.
    private func dock(unit: CGFloat) -> some View {
        let open = Path(roundedRect: Self.posts[1], cornerRadius: 3.5)
        return ZStack {
            GridShape(outline: Path { p in
                p.addRoundedRect(in: Self.posts[0], cornerSize: CGSize(width: 3.5, height: 3.5))
                p.addRoundedRect(in: Self.posts[2], cornerSize: CGSize(width: 3.5, height: 3.5))
            })
            .fill(Dachshund.slate)
            GridShape(outline: open).fill(Dachshund.lime).opacity(pose.dockLit ? 1 : 0)
            GridShape(outline: open).stroke(Dachshund.lime, lineWidth: 1.8 * unit)
        }
    }

    private func part(_ outline: Path, _ color: Color) -> some View {
        GridShape(outline: outline).fill(color)
    }

    /// A point on the grid as a fraction of the scene, for rotating and scaling parts about it.
    private func anchor(_ point: CGPoint) -> UnitPoint {
        UnitPoint(x: point.x / Self.gridWidth, y: point.y / 100)
    }

    /// Two short curves at the dog's nose when its head is down.
    private static let sniffMarks = Path { p in
        p.move(to: CGPoint(x: 93, y: 66.5))
        p.addQuadCurve(to: CGPoint(x: 94.5, y: 71), control: CGPoint(x: 95.5, y: 68.5))
        p.move(to: CGPoint(x: 96, y: 64.5))
        p.addQuadCurve(to: CGPoint(x: 98, y: 71), control: CGPoint(x: 99.5, y: 67.5))
    }
}
