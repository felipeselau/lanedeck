import AppKit
import SwiftUI

extension NSColor {
    static let quiet = NSColor(name: nil) { appearance in
        switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua]) {
        case .darkAqua: NSColor(white: 1, alpha: 0.7)
        case .accessibilityHighContrastAqua: .black
        case .accessibilityHighContrastDarkAqua: .white
        default: NSColor(white: 0, alpha: 0.67)
        }
    }

    static let readableLink = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.6, green: 0.8, blue: 1, alpha: 1) : NSColor(srgbRed: 0, green: 0.3, blue: 0.68, alpha: 1)
    }

    static let danger = NSColor(srgbRed: 0.79, green: 0.11, blue: 0.13, alpha: 1)
}

extension ShapeStyle where Self == Color {
    static var quiet: Color { Color(nsColor: .quiet) }
    static var danger: Color { Color(nsColor: .danger) }
}

struct ReadableLink: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color(nsColor: .readableLink))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(Rectangle())
    }
}
