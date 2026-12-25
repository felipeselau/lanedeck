import AppKit

@MainActor
enum AppIcon: String, CaseIterable {
    case ahead = "a"
    case bend = "b"
    case approach = "c"

    nonisolated static let current = AppIcon.ahead
    static let sizes = [16, 32, 64, 128, 256, 512, 1024]

    private static let tile = IconBrush.rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 190)

    static func export(to directory: URL) {
        create(directory)
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let suffix = scale == 2 ? "@2x" : ""
                write(current.image(pixels: points * scale), to: directory.appendingPathComponent("icon_\(points)x\(points)\(suffix).png"))
            }
        }
    }

    static func exportIdentity(to directory: URL) {
        create(directory)
        for icon in allCases {
            write(icon.image(pixels: 1024), to: directory.appendingPathComponent("icon-\(icon.rawValue).png"))
            write(IdentitySheet.status(icon), to: directory.appendingPathComponent("status-\(icon.rawValue).png"))
        }
        write(IdentitySheet.proposals(), to: directory.appendingPathComponent("proposals.png"))
    }

    func image(pixels: Int) -> CGImage? {
        guard let context = IconBrush.canvas(width: pixels, height: pixels) else { return nil }
        context.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
        let brush = IconBrush(context: context, isSmall: pixels <= 32)
        brush.shadow(of: Self.tile, IconBrush.color(0x000000, 0.3), drop: 10, blur: 22)
        brush.clipped(to: Self.tile) {
            switch self {
            case .ahead: AheadIcon.draw(brush)
            case .bend: BendIcon.draw(brush)
            case .approach: ApproachIcon.draw(brush)
            }
        }
        if !brush.isSmall { brush.rim(Self.tile, width: 4, top: 0.6, bottom: 0.16) }
        return context.makeImage()
    }

    private static func create(_ directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private static func write(_ image: CGImage?, to url: URL) {
        guard let image else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
    }
}
