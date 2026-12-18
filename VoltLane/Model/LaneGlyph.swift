import CoreGraphics

/// The negative space between the two strokes is also the lane marking.
/// Geometry is shared between the installed icon, the sidebar and the launch view.
enum LaneGlyph {
    // All coordinates use a 1024 pt canvas, with its origin at the top left.
    static let approach: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 146, y: 256))
        p.addLine(to: CGPoint(x: 263, y: 256))
        p.addCurve(to: CGPoint(x: 379, y: 333), control1: CGPoint(x: 328, y: 256), control2: CGPoint(x: 355, y: 280))
        p.addLine(to: CGPoint(x: 464, y: 523))
        p.addCurve(to: CGPoint(x: 357, y: 687), control1: CGPoint(x: 436, y: 570), control2: CGPoint(x: 408, y: 636))
        p.addCurve(to: CGPoint(x: 300, y: 598), control1: CGPoint(x: 332, y: 663), control2: CGPoint(x: 317, y: 632))
        p.addLine(to: CGPoint(x: 130, y: 284))
        p.addQuadCurve(to: CGPoint(x: 146, y: 256), control: CGPoint(x: 116, y: 256))
        p.closeSubpath()
        return p.copy()!
    }()

    static let express: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 367, y: 722))
        p.addCurve(to: CGPoint(x: 578, y: 379), control1: CGPoint(x: 504, y: 576), control2: CGPoint(x: 485, y: 523))
        p.addCurve(to: CGPoint(x: 835, y: 226), control1: CGPoint(x: 655, y: 258), control2: CGPoint(x: 734, y: 226))
        p.addLine(to: CGPoint(x: 893, y: 226))
        p.addQuadCurve(to: CGPoint(x: 903, y: 251), control: CGPoint(x: 917, y: 226))
        p.addCurve(to: CGPoint(x: 616, y: 737), control1: CGPoint(x: 761, y: 416), control2: CGPoint(x: 711, y: 593))
        p.addCurve(to: CGPoint(x: 367, y: 722), control1: CGPoint(x: 542, y: 847), control2: CGPoint(x: 440, y: 825))
        p.closeSubpath()
        return p.copy()!
    }()

    /// A tapered cut, following the radius of the outer lane.
    static let glint: CGPath = {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: 480, y: 741))
        p.addCurve(to: CGPoint(x: 782, y: 297), control1: CGPoint(x: 594, y: 639), control2: CGPoint(x: 630, y: 419))
        p.addCurve(to: CGPoint(x: 480, y: 741), control1: CGPoint(x: 662, y: 442), control2: CGPoint(x: 617, y: 661))
        return p.copy()!
    }()
}
