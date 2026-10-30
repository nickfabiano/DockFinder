import SwiftUI

/// The Dock Finder dachshund, side on and facing right, on a grid 100 points tall with the ground at
/// y = 72. The app icon (DockRider/Assets.xcassets/AppIcon), the logo (WienerMark) and the opening
/// animation (LaunchScene) are all drawn from these outlines.
enum Dachshund {
    static let lime = Color(red: 185 / 255, green: 242 / 255, blue: 76 / 255)
    /// The far legs and the ear, a shade darker than the rest of the dog.
    static let shade = Color(red: 134 / 255, green: 179 / 255, blue: 58 / 255)
    static let navy = Color(red: 29 / 255, green: 36 / 255, blue: 51 / 255)
    /// The dock posts and the ground.
    static let slate = Color(red: 86 / 255, green: 97 / 255, blue: 122 / 255)

    static let ground: CGFloat = 72
    /// Where the moving parts turn: the tops of the legs, the base of the neck and the root of the tail.
    static let frontLegTop = CGPoint(x: 62.5, y: 62)
    static let hindLegTop = CGPoint(x: 18, y: 58)
    static let neck = CGPoint(x: 62, y: 55)
    static let tailRoot = CGPoint(x: 15.5, y: 49.5)

    /// Thin and tapering, carried up behind.
    static let tail = Path { p in
        p.move(to: CGPoint(x: 15, y: 50.6))
        p.addCurve(to: CGPoint(x: 2.6, y: 41.2), control1: CGPoint(x: 10, y: 49.2), control2: CGPoint(x: 5.6, y: 46.2))
        p.addCurve(to: CGPoint(x: 3.5, y: 40.6), control1: CGPoint(x: 2.2, y: 40.5), control2: CGPoint(x: 2.9, y: 40))
        p.addCurve(to: CGPoint(x: 15.6, y: 48.2), control1: CGPoint(x: 6.6, y: 44.4), control2: CGPoint(x: 10.6, y: 47))
        p.closeSubpath()
    }

    /// From the rump along the back to the deep chest, then the tucked-up belly. No legs or head.
    static let body = Path { p in
        p.move(to: CGPoint(x: 15, y: 50))
        p.addCurve(to: CGPoint(x: 34, y: 48.4), control1: CGPoint(x: 20, y: 47.6), control2: CGPoint(x: 27, y: 48))
        p.addCurve(to: CGPoint(x: 61, y: 49.5), control1: CGPoint(x: 48, y: 48.9), control2: CGPoint(x: 56, y: 49))
        p.addCurve(to: CGPoint(x: 69.6, y: 58), control1: CGPoint(x: 66, y: 50), control2: CGPoint(x: 69.6, y: 54))
        p.addCurve(to: CGPoint(x: 63, y: 66), control1: CGPoint(x: 69.6, y: 62), control2: CGPoint(x: 67, y: 65))
        p.addCurve(to: CGPoint(x: 34, y: 63.6), control1: CGPoint(x: 55, y: 67.6), control2: CGPoint(x: 46, y: 66.6))
        p.addCurve(to: CGPoint(x: 22, y: 62.6), control1: CGPoint(x: 30, y: 61.6), control2: CGPoint(x: 25, y: 61.6))
        p.addCurve(to: CGPoint(x: 11.6, y: 55), control1: CGPoint(x: 16, y: 63.6), control2: CGPoint(x: 11.6, y: 60))
        p.addCurve(to: CGPoint(x: 15, y: 50), control1: CGPoint(x: 11.6, y: 52.6), control2: CGPoint(x: 13, y: 50.8))
        p.closeSubpath()
    }

    /// The neck and head together, so the neck bends when the head lowers to sniff: long narrow snout, slight stop.
    static let head = Path { p in
        p.move(to: CGPoint(x: 58, y: 52))
        p.addCurve(to: CGPoint(x: 67, y: 41.5), control1: CGPoint(x: 60, y: 48), control2: CGPoint(x: 63, y: 44.5))
        p.addCurve(to: CGPoint(x: 74.5, y: 38.5), control1: CGPoint(x: 69, y: 40), control2: CGPoint(x: 71.5, y: 38.5))
        p.addCurve(to: CGPoint(x: 80, y: 40.5), control1: CGPoint(x: 77, y: 38.5), control2: CGPoint(x: 78.5, y: 39.5))
        p.addCurve(to: CGPoint(x: 91.5, y: 43.5), control1: CGPoint(x: 84, y: 41.5), control2: CGPoint(x: 88, y: 42.5))
        p.addCurve(to: CGPoint(x: 91.8, y: 46.3), control1: CGPoint(x: 93, y: 44), control2: CGPoint(x: 93.3, y: 45.8))
        p.addCurve(to: CGPoint(x: 80, y: 47.4), control1: CGPoint(x: 88, y: 47), control2: CGPoint(x: 84, y: 47.6))
        p.addCurve(to: CGPoint(x: 74, y: 50.5), control1: CGPoint(x: 77.5, y: 47.3), control2: CGPoint(x: 75.5, y: 48.5))
        p.addCurve(to: CGPoint(x: 69, y: 59), control1: CGPoint(x: 72, y: 53), control2: CGPoint(x: 70, y: 56))
        p.addCurve(to: CGPoint(x: 58, y: 52), control1: CGPoint(x: 66, y: 58), control2: CGPoint(x: 61, y: 56))
        p.closeSubpath()
    }

    /// The long ear hanging beside the head.
    static let ear = Path { p in
        p.move(to: CGPoint(x: 73.5, y: 40.5))
        p.addCurve(to: CGPoint(x: 69.8, y: 49.5), control1: CGPoint(x: 70.5, y: 41), control2: CGPoint(x: 69.3, y: 45))
        p.addCurve(to: CGPoint(x: 74, y: 51), control1: CGPoint(x: 70.2, y: 52.5), control2: CGPoint(x: 72.6, y: 53.2))
        p.addCurve(to: CGPoint(x: 75.6, y: 41.3), control1: CGPoint(x: 75.4, y: 48.6), control2: CGPoint(x: 76.2, y: 44.5))
        p.closeSubpath()
    }

    /// A short front leg with its paw pointing forward.
    static let frontLeg = Path { p in
        p.move(to: CGPoint(x: 60, y: 62))
        p.addCurve(to: CGPoint(x: 63, y: 67.5), control1: CGPoint(x: 62, y: 63.1), control2: CGPoint(x: 63.5, y: 65.3))
        p.addLine(to: CGPoint(x: 62.6, y: 70.58))
        p.addCurve(to: CGPoint(x: 65, y: 71.9), control1: CGPoint(x: 62.6, y: 71.35), control2: CGPoint(x: 63.5, y: 71.9))
        p.addLine(to: CGPoint(x: 68.6, y: 71.9))
        p.addCurve(to: CGPoint(x: 68.6, y: 70.85), control1: CGPoint(x: 69.6, y: 71.9), control2: CGPoint(x: 69.6, y: 71.13))
        p.addLine(to: CGPoint(x: 66.6, y: 70.41))
        p.addLine(to: CGPoint(x: 66.6, y: 67.5))
        p.addCurve(to: CGPoint(x: 65, y: 62), control1: CGPoint(x: 67, y: 65.3), control2: CGPoint(x: 66.6, y: 63.1))
        p.closeSubpath()
    }

    /// A hind leg: thigh, hock and paw.
    static let hindLeg = Path { p in
        p.move(to: CGPoint(x: 12, y: 56))
        p.addCurve(to: CGPoint(x: 16.5, y: 62.83), control1: CGPoint(x: 12, y: 59.25), control2: CGPoint(x: 14, y: 61.52))
        p.addLine(to: CGPoint(x: 15.6, y: 67.05))
        p.addLine(to: CGPoint(x: 16, y: 70.3))
        p.addCurve(to: CGPoint(x: 18.3, y: 71.6), control1: CGPoint(x: 16, y: 71.14), control2: CGPoint(x: 17, y: 71.6))
        p.addLine(to: CGPoint(x: 21.6, y: 71.6))
        p.addCurve(to: CGPoint(x: 21.6, y: 70.43), control1: CGPoint(x: 22.6, y: 71.6), control2: CGPoint(x: 22.6, y: 70.69))
        p.addLine(to: CGPoint(x: 20, y: 70.04))
        p.addLine(to: CGPoint(x: 20.6, y: 66.4))
        p.addCurve(to: CGPoint(x: 24, y: 60.29), control1: CGPoint(x: 21.6, y: 64.45), control2: CGPoint(x: 23.6, y: 62.5))
        p.addCurve(to: CGPoint(x: 12, y: 56), control1: CGPoint(x: 22, y: 57.3), control2: CGPoint(x: 16, y: 55))
        p.closeSubpath()
    }


    /// The eye and the tip of the nose, drawn over `head`.
    static let eyeAndNose = Path { p in
        p.addEllipse(in: CGRect(x: 79.25, y: 41.75, width: 2.3, height: 1.7))
        p.addEllipse(in: CGRect(x: 91.05, y: 43.65, width: 2.5, height: 2.5))
    }
}

/// A path on a 100-point-tall grid, scaled so the grid fills the view's height. `placement` moves the
/// path on the grid first (the logo shrinks and centers the dog that way).
struct GridShape: Shape {
    var outline: Path
    var placement: CGAffineTransform = .identity

    func path(in rect: CGRect) -> Path {
        let scale = rect.height / 100
        return outline
            .applying(placement)
            .applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: rect.minX, ty: rect.minY))
    }
}
