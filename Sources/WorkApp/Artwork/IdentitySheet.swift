import AppKit
import CoreText

@MainActor
enum IdentitySheet {
    private static let sizes: [CGFloat] = [256, 128, 64, 32, 16]
    private static let ink: UInt32 = 0x16181D
    private static let paper: UInt32 = 0xF5F6F8

    static func proposals() -> CGImage? {
        let size = CGSize(width: 2200, height: 1790)
        guard let context = IconBrush.canvas(width: Int(size.width), height: Int(size.height)) else { return nil }
        fill(CGRect(origin: .zero, size: size), 0xFFFFFF, in: context)
        text("Lanedeck: três leituras de raias", at: CGPoint(x: 60, y: 1690), size: 44, weight: .semibold, hex: ink, in: context)
        text(
            "Ícone do app em 256, 128, 64, 32 e 16 px. Ícone da barra de menus em 18 e 16 pt, nos dois estados.",
            at: CGPoint(x: 60, y: 1648), size: 22, hex: 0x5B616E, in: context
        )
        for (index, icon) in AppIcon.allCases.enumerated() {
            let bottom = CGFloat(1100 - index * 530)
            about(icon, at: CGPoint(x: 60, y: bottom), in: context)
            desk(icon, frame: CGRect(x: 600, y: bottom, width: 760, height: 490), isDark: false, in: context)
            desk(icon, frame: CGRect(x: 1390, y: bottom, width: 760, height: 490), isDark: true, in: context)
        }
        return context.makeImage()
    }

    static func status(_ icon: AppIcon) -> CGImage? {
        guard let context = IconBrush.canvas(width: 1200, height: 560) else { return nil }
        for isDark in [false, true] {
            let left: CGFloat = isDark ? 600 : 0
            let hex = isDark ? paper : ink
            fill(CGRect(x: left, y: 0, width: 600, height: 560), isDark ? 0x1D1F23 : 0xF2F3F5, in: context)
            fill(CGRect(x: left, y: 512, width: 600, height: 48), isDark ? 0x2C2F35 : 0xFFFFFF, in: context)
            for (index, needsAttention) in [false, true].enumerated() {
                let x = left + 48 + CGFloat(index) * 270
                glyph(icon, needsAttention, at: CGPoint(x: x, y: 518), scale: 2, hex: hex, in: context)
                glyph(icon, needsAttention, at: CGPoint(x: x, y: 240), scale: 13, hex: hex, in: context)
                text(needsAttention ? "Pede você" : "Calmo", at: CGPoint(x: x, y: 190), size: 20, weight: .medium, hex: hex, in: context)
                for (row, side) in StatusIcon.sides.enumerated() {
                    let y = 110 - CGFloat(row) * 64
                    glyph(icon, needsAttention, at: CGPoint(x: x, y: y + 9), side: side, scale: 1, hex: hex, in: context)
                    glyph(icon, needsAttention, at: CGPoint(x: x + 48, y: y), side: side, scale: 2, hex: hex, in: context)
                    text("\(Int(side)) pt, 1x e 2x", at: CGPoint(x: x + 104, y: y + 12), size: 14, hex: 0x858B98, in: context)
                }
            }
        }
        return context.makeImage()
    }

    private static func about(_ icon: AppIcon, at origin: CGPoint, in context: CGContext) {
        let (name, lines): (String, [String]) = switch icon {
        case .ahead: ("A. Dianteira", ["Um todo dividido em raias.", "A que precisa de você", "avança à frente das outras."])
        case .bend: ("B. Curva", ["Raias de uma pista na mesma", "curva. A sua entra em destaque", "e para onde você parou."])
        case .approach: ("C. Chegada", ["Raias em profundidade. A que", "chama você chega perto, a", "concluída fica ao longe."])
        }
        text(name, at: CGPoint(x: origin.x, y: origin.y + 446), size: 36, weight: .semibold, hex: ink, in: context)
        if icon == .current {
            text("Recomendada", at: CGPoint(x: origin.x, y: origin.y + 408), size: 20, weight: .semibold, hex: icon.palette.accent, in: context)
        }
        for (index, line) in lines.enumerated() {
            text(line, at: CGPoint(x: origin.x, y: origin.y + 356 - CGFloat(index) * 34), size: 25, hex: 0x3B404B, in: context)
        }
        for (index, entry) in icon.palette.entries.enumerated() {
            let x = origin.x + CGFloat(index) * 122
            let swatch = IconBrush.rounded(CGRect(x: x, y: origin.y + 96, width: 106, height: 106), 24)
            context.setFillColor(IconBrush.color(entry.hex))
            context.addPath(swatch)
            context.fillPath()
            context.setStrokeColor(IconBrush.color(0x000000, 0.14))
            context.setLineWidth(1)
            context.addPath(swatch)
            context.strokePath()
            text(entry.name, at: CGPoint(x: x, y: origin.y + 64), size: 18, weight: .medium, hex: ink, in: context)
            text("#" + String(format: "%06X", entry.hex), at: CGPoint(x: x, y: origin.y + 38), size: 17, hex: 0x5B616E, in: context)
        }
    }

    private static func desk(_ icon: AppIcon, frame: CGRect, isDark: Bool, in context: CGContext) {
        let hex = isDark ? paper : ink
        context.saveGState()
        context.addPath(IconBrush.rounded(frame, 28))
        context.clip()
        fill(frame, isDark ? icon.palette.dark : icon.palette.light, in: context)
        var x = frame.minX + 48
        for side in sizes {
            if let image = icon.image(pixels: Int(side)) {
                context.draw(image, in: CGRect(x: x, y: frame.minY + 318 - side / 2, width: side, height: side))
            }
            x += side + 42
        }
        for (index, needsAttention) in [false, true].enumerated() {
            let bar = CGRect(x: frame.minX, y: frame.minY + 74 - CGFloat(index) * 62, width: frame.width, height: 48)
            context.setFillColor(IconBrush.color(0xFFFFFF, isDark ? 0.12 : 0.8))
            context.fill(bar)
            text(
                needsAttention ? "Uma frente precisa de você" : "Calmo",
                at: CGPoint(x: bar.minX + 48, y: bar.minY + 16), size: 22, weight: .medium, hex: hex, in: context
            )
            for (place, side) in StatusIcon.sides.enumerated() {
                let origin = CGPoint(x: bar.maxX - 384 + CGFloat(place) * 58, y: bar.midY - side)
                glyph(icon, needsAttention, at: origin, side: side, scale: 2, hex: hex, in: context)
            }
            battery(at: CGPoint(x: bar.maxX - 266, y: bar.minY + 13), hex: hex, in: context)
            text("sex. 25 dez. 14:32", at: CGPoint(x: bar.maxX - 202, y: bar.minY + 16), size: 20, hex: hex, in: context)
        }
        context.restoreGState()
    }

    private static func battery(at origin: CGPoint, hex: UInt32, in context: CGContext) {
        context.setStrokeColor(IconBrush.color(hex, 0.6))
        context.setLineWidth(2)
        context.addPath(IconBrush.rounded(CGRect(x: origin.x + 1, y: origin.y + 1, width: 40, height: 20), 6))
        context.strokePath()
        context.setFillColor(IconBrush.color(hex))
        context.addPath(IconBrush.rounded(CGRect(x: origin.x + 4, y: origin.y + 4, width: 26, height: 14), 3))
        context.addPath(IconBrush.rounded(CGRect(x: origin.x + 44, y: origin.y + 7, width: 3, height: 8), 1.5))
        context.fillPath()
    }

    private static func glyph(
        _ icon: AppIcon, _ needsAttention: Bool, at origin: CGPoint, side: CGFloat = 18, scale: CGFloat,
        hex: UInt32, in context: CGContext
    ) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(IconBrush.color(hex))
        context.addPath(StatusIcon.path(needsAttention: needsAttention, style: icon, side: side))
        context.fillPath()
        context.restoreGState()
    }

    private static func fill(_ rect: CGRect, _ hex: UInt32, in context: CGContext) {
        context.setFillColor(IconBrush.color(hex))
        context.fill(rect)
    }

    private static func text(
        _ string: String, at origin: CGPoint, size: CGFloat, weight: NSFont.Weight = .regular, hex: UInt32, in context: CGContext
    ) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: weight),
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): IconBrush.color(hex),
        ]
        context.textPosition = origin
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes)), context)
    }
}
