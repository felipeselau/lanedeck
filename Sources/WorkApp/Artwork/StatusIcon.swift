import AppKit

enum StatusIcon {
    static let sides: [CGFloat] = [18, 16]

    static func image(needsAttention: Bool, style: AppIcon = .current) -> NSImage {
        image(needsAttention: needsAttention, style: style, side: 18)
    }

    static func image(needsAttention: Bool, style: AppIcon, side: CGFloat) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.setFillColor(.black)
            context.addPath(path(needsAttention: needsAttention, style: style, side: side))
            context.fillPath()
            return true
        }
        image.isTemplate = true
        return image
    }

    static func path(needsAttention: Bool, style: AppIcon, side: CGFloat = 18) -> CGPath {
        switch style {
        case .ahead: ahead(needsAttention, side)
        case .bend: bend(needsAttention, side)
        case .approach: approach(needsAttention, side)
        }
    }

    private static func ahead(_ isAhead: Bool, _ side: CGFloat) -> CGPath {
        let radius = side / 2 - 2
        let step = CGFloat(2).squareRoot() / 2
        let path = CGMutablePath()
        for (index, band) in [(-radius, -5 * step), (-3 * step, 3 * step), (5 * step, radius)].enumerated() {
            let slide: CGFloat = isAhead && index == 1 ? 6 * step : 0
            let disc = CGPath(ellipseIn: CGRect(x: slide - radius, y: -radius, width: radius * 2, height: radius * 2), transform: nil)
            path.addPath(disc.intersection(CGPath(rect: CGRect(x: -9, y: band.0, width: 24, height: band.1 - band.0), transform: nil)))
        }
        let center = side / 2 - (isAhead ? 1 : 0)
        var turn = CGAffineTransform(translationX: center, y: center).rotated(by: .pi / 4)
        return path.copy(using: &turn) ?? path
    }

    private static func bend(_ isAhead: Bool, _ side: CGFloat) -> CGPath {
        let outer = side - 2
        let lanes: [(from: CGFloat, to: CGFloat, end: CGFloat)] = isAhead
            ? [(outer - 2, outer, 90), (outer - 8, outer - 4, 116), (outer - 12, outer - 10, 90)]
            : [(outer - 3, outer, 90), (outer - 8, outer - 5, 90), (outer - 13, outer - 10, 90)]
        let path = CGMutablePath()
        for lane in lanes {
            let line = CGMutablePath()
            line.addArc(
                center: CGPoint(x: side - 1, y: 1), radius: (lane.from + lane.to) / 2,
                startAngle: .pi, endAngle: lane.end * .pi / 180, clockwise: true
            )
            let stroke = line.copy(strokingWithWidth: lane.to - lane.from, lineCap: lane.end > 90 ? .round : .butt, lineJoin: .miter, miterLimit: 4)
            path.addPath(stroke.intersection(CGPath(rect: CGRect(x: 0, y: 1, width: side, height: side), transform: nil)))
        }
        return path
    }

    private static func approach(_ isNear: Bool, _ side: CGFloat) -> CGPath {
        let middle = side / 2
        let top = side - 2
        let nears: [CGFloat] = isNear ? [7, 1, 7] : [3, 3, 3]
        let path = CGMutablePath()
        for (index, near) in nears.enumerated() {
            func point(_ edge: CGFloat, _ y: CGFloat) -> CGPoint {
                let depth = (y - 1) / (top - 1)
                let half: CGFloat = isNear ? 3 - depth : 2
                let inner = half + 1
                let outer = middle - 1 - depth * 2
                let offset = index == 1 ? edge * half : index == 0 ? (edge < 0 ? -outer : -inner) : (edge < 0 ? inner : outer)
                return CGPoint(x: middle + offset, y: y)
            }
            path.addLines(between: [point(-1, near), point(-1, top), point(1, top), point(1, near)])
            path.closeSubpath()
        }
        return path
    }
}
