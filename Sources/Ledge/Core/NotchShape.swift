import SwiftUI

/// The island outline: concave "shoulders" at the top that blend into the menu bar,
/// and rounded corners at the bottom.
///
///   ╮                ╭      ← topRadius (curves outward, like the hardware notch)
///   │                │
///   ╰────────────────╯      ← bottomRadius
///
/// Both radii are `animatableData`, so SwiftUI interpolates them with the same spring that
/// animates the size. Without this the corners would snap instead of morphing.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = min(topRadius, r.width / 4)
        let b = min(bottomRadius, (r.width - 2 * t) / 2, max(0, r.height - t))
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        // top-left shoulder
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t),
                       control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        // bottom-left corner: a true circular arc of radius b (concentric with inner cards)
        p.addArc(tangent1End: CGPoint(x: r.minX + t, y: r.maxY),
                 tangent2End: CGPoint(x: r.minX + t + b, y: r.maxY), radius: b)
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        // bottom-right corner
        p.addArc(tangent1End: CGPoint(x: r.maxX - t, y: r.maxY),
                 tangent2End: CGPoint(x: r.maxX - t, y: r.maxY - b), radius: b)
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        // top-right shoulder
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY),
                       control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}
