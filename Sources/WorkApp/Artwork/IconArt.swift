import CoreGraphics

@MainActor
enum AheadIcon {
    static func draw(_ brush: IconBrush) {
        typealias Brush = IconBrush
        brush.gradient(
            brush.isSmall
                ? [Brush.color(0x2F63C0), Brush.color(0x1B3F8C), Brush.color(0x10265A)]
                : [Brush.color(0x24509E), Brush.color(0x10275A), Brush.color(0x081430)],
            from: CGPoint(x: 340, y: 924), to: CGPoint(x: 660, y: 100)
        )
        brush.glow(Brush.color(0x6FA8FF, 0.45), at: CGPoint(x: 512, y: 960), radius: 620)
        let shade = Brush.color(0x020716, 0.55)
        let upper = [Brush.color(0xFFFFFF, 0.78), Brush.color(0xDCE9FF, 0.5)]
        let lower = [Brush.color(0xFFFFFF, 0.42), Brush.color(0xDCE9FF, 0.24)]
        let lit = [Brush.color(0xFFFFFF), Brush.color(0xDCE9FF, 0.94)]
        if brush.isSmall {
            brush.glass(lane(-320, -136, 0, radius: 320, corner: 8), tint: [Brush.color(0xC4D8FF, 0.6), Brush.color(0xC4D8FF, 0.46)], shade: shade, drop: 0)
            brush.glass(lane(136, 320, 0, radius: 320, corner: 8), tint: upper, shade: shade, drop: 0)
            brush.glass(lane(-86, 86, 120, radius: 310, corner: 16), tint: [Brush.color(0xFFFFFF), Brush.color(0xFFFFFF)], shade: shade, drop: 0)
        } else {
            brush.glass(lane(-300, -104, 0, radius: 290, corner: 26), tint: lower, shade: shade)
            brush.glass(lane(104, 300, 0, radius: 290, corner: 26), tint: upper, shade: shade)
            brush.glass(lane(-84, 84, 130, radius: 290, corner: 26), tint: lit, shade: shade, drop: 24)
        }
    }

    private static func lane(_ lower: CGFloat, _ upper: CGFloat, _ slide: CGFloat, radius outer: CGFloat, corner: CGFloat) -> CGPath {
        let radius = outer - corner
        let disc = CGPath(ellipseIn: CGRect(x: slide - radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil)
        let band = CGPath(rect: CGRect(x: -512, y: lower + corner, width: 1024, height: upper - lower - corner * 2), transform: nil)
        var turn = CGAffineTransform(translationX: 490, y: 490).rotated(by: .pi / 4)
        let piece = IconBrush.soft(disc.intersection(band), corner)
        return piece.copy(using: &turn) ?? piece
    }
}

@MainActor
enum BendIcon {
    static func draw(_ brush: IconBrush) {
        typealias Brush = IconBrush
        brush.gradient(
            brush.isSmall
                ? [Brush.color(0xD8483F), Brush.color(0xB02A32), Brush.color(0x861A28)]
                : [Brush.color(0xD0453C), Brush.color(0x9C2230), Brush.color(0x560C1C)],
            from: CGPoint(x: 340, y: 924), to: CGPoint(x: 660, y: 100)
        )
        let shade = Brush.color(0x2C0410, 0.5)
        let far = [Brush.color(0xFFFFFF, 0.46), Brush.color(0xFFE4DE, 0.26)]
        let close = [Brush.color(0xFFFFFF, 0.34), Brush.color(0xFFE4DE, 0.18)]
        let width: CGFloat = brush.isSmall ? 152 : 176
        brush.glass(lane(844, until: 60, width: width), tint: far, shade: shade, drop: 12)
        brush.glass(lane(444, until: 60, width: width), tint: close, shade: shade, drop: 12)
        brush.glass(
            lane(644, until: 118, width: width),
            tint: [Brush.color(0xFFFFFF), Brush.color(0xFFEDE8, 0.94)], shade: shade, drop: 24
        )
    }

    private static func lane(_ radius: CGFloat, until degrees: CGFloat, width: CGFloat) -> CGPath {
        let line = CGMutablePath()
        line.addArc(
            center: CGPoint(x: 1000, y: 24), radius: radius, startAngle: .pi * 1.1, endAngle: degrees * .pi / 180, clockwise: true
        )
        return line.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 1)
    }
}

@MainActor
enum ApproachIcon {
    static func draw(_ brush: IconBrush) {
        typealias Brush = IconBrush
        brush.gradient(
            brush.isSmall
                ? [Brush.color(0x565B66), Brush.color(0x363A43), Brush.color(0x23262C)]
                : [Brush.color(0x4A4E57), Brush.color(0x24272D), Brush.color(0x121418)],
            from: CGPoint(x: 340, y: 924), to: CGPoint(x: 660, y: 100)
        )
        let shade = Brush.color(0x000000, 0.5)
        let near = [Brush.color(0xFFFFFF, 0.72), Brush.color(0xFFFFFF, 0.42)]
        let far = [Brush.color(0xFFFFFF, 0.36), Brush.color(0xFFFFFF, 0.2)]
        if !brush.isSmall {
            brush.glass(lane(-2, 610, 790), tint: far, shade: shade)
            brush.glass(lane(2, 610, 790), tint: far, shade: shade)
        }
        brush.glass(lane(-1, 410, 790), tint: near, shade: shade)
        brush.glass(lane(1, 410, 790), tint: near, shade: shade)
        brush.glass(lane(0, -40, 790), tint: [Brush.color(0xFFD27A), Brush.color(0xF79A1E)], shade: shade, drop: 24)
    }

    private static func lane(_ index: CGFloat, _ near: CGFloat, _ far: CGFloat) -> CGPath {
        let r: CGFloat = 24
        func point(_ side: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: 512 + (index * 350 + side * 163) * (1240 - y) / 1140 - side * r, y: y)
        }
        return IconBrush.polygon([point(-1, near + r), point(-1, far - r), point(1, far - r), point(1, near + r)], r)
    }
}
