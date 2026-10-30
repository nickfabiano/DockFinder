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
