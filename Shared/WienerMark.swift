import SwiftUI

/// The logo, as on the app icon: the dachshund with a bike wheel under its hips and another under its
/// chest instead of legs. Drawn on the icon's 100-point grid and scaled to `size`. Shared by the
/// Lock Screen and the Dynamic Island (DockRiderWidgets).
struct WienerMark: View {
    static let lime = Dachshund.lime
    /// Shrinks the dog and its wheels a little and centers them, as on the app icon.
    static let placement = CGAffineTransform(a: 0.94, b: 0, c: 0, d: 0.94, tx: 4.88, ty: -2.99)
    static let wheelCenters = [CGPoint(x: 19, y: 69), CGPoint(x: 61, y: 69)]
    static let wheelRadius: CGFloat = 9.5

    var size: CGFloat

    var body: some View {
        let unit = size / 100 * Self.placement.a
        ZStack {
            shape(Dachshund.tail).fill(Dachshund.lime)
            shape(Dachshund.body).fill(Dachshund.lime)
            shape(Dachshund.head).fill(Dachshund.lime)
            shape(Dachshund.ear).fill(Dachshund.shade)
            shape(Dachshund.eyeAndNose).fill(Dachshund.navy)
            shape(Self.spokes).stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1.3 * unit, lineCap: .round))
            shape(Self.rims).stroke(.white, lineWidth: 3 * unit)
            shape(Self.hubs).fill(.white)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func shape(_ outline: Path) -> GridShape {
        GridShape(outline: outline, placement: Self.placement)
    }

    private static let rims = Path { p in
        let r = WienerMark.wheelRadius
        for c in WienerMark.wheelCenters {
            p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        }
    }

    /// Four spokes across each wheel, every 45 degrees.
    private static let spokes = Path { p in
        let r = WienerMark.wheelRadius
        for c in WienerMark.wheelCenters {
            for step in 0..<4 {
                let angle = Double(step) * .pi / 4
                let dx = r * cos(angle), dy = r * sin(angle)
                p.move(to: CGPoint(x: c.x + dx, y: c.y + dy))
                p.addLine(to: CGPoint(x: c.x - dx, y: c.y - dy))
            }
        }
    }

    private static let hubs = Path { p in
        for c in WienerMark.wheelCenters {
            p.addEllipse(in: CGRect(x: c.x - 2.6, y: c.y - 2.6, width: 5.2, height: 5.2))
        }
    }
}
