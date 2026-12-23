import SwiftUI

/// The island outline: flat top that flares into the menu bar with concave "ears",
/// rounded bottom corners. Both radii animate.
struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var earRadius: CGFloat = Layout.earRadius

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(bottomRadius, earRadius) }
        set { (bottomRadius, earRadius) = (newValue.first, newValue.second) }
    }

    func path(in rect: CGRect) -> Path {
        let ear = min(earRadius, rect.width / 4)
        let radius = min(bottomRadius, (rect.width - 2 * ear) / 2, max(rect.height - ear, 0))
        let (w, h) = (rect.width, rect.height)

        var path = Path()
        path.move(to: CGPoint(x: 0, y: 0))
        path.addQuadCurve(to: CGPoint(x: ear, y: ear), control: CGPoint(x: ear, y: 0))
        path.addLine(to: CGPoint(x: ear, y: h - radius))
        path.addQuadCurve(to: CGPoint(x: ear + radius, y: h), control: CGPoint(x: ear, y: h))
        path.addLine(to: CGPoint(x: w - ear - radius, y: h))
        path.addQuadCurve(to: CGPoint(x: w - ear, y: h - radius), control: CGPoint(x: w - ear, y: h))
        path.addLine(to: CGPoint(x: w - ear, y: ear))
        path.addQuadCurve(to: CGPoint(x: w, y: 0), control: CGPoint(x: w - ear, y: 0))
        path.closeSubpath()
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}
