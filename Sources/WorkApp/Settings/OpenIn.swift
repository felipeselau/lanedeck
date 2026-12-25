import AppKit
import WorkCore

@MainActor
enum OpenIn {
    static let editors = [
        "com.microsoft.VSCode", "com.todesktop.230313mzl4w4u92", "dev.zed.Zed", "com.exafunction.windsurf", "com.sublimetext.4",
        "com.apple.dt.Xcode", "com.jetbrains.intellij", "com.jetbrains.WebStorm", "com.jetbrains.pycharm", "com.panic.Nova",
        "com.barebones.bbedit",
    ]
    static let terminals = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "net.kovidgoyal.kitty", "dev.warp.Warp-Stable",
        "com.github.wez.wezterm", "org.alacritty",
    ]

    static func installed(_ identifiers: [String]) -> [String] {
        identifiers.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) != nil }
    }

    static func name(_ identifier: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else { return identifier }
        return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
    }

    static func chosen(_ choice: String?, from identifiers: [String]) -> String? {
        let installed = installed(identifiers)
        return choice.flatMap { installed.contains($0) ? $0 : nil } ?? installed.first
    }

    static func open(_ folder: URL, with identifier: String?) {
        guard let identifier, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) else {
            NSWorkspace.shared.activateFileViewerSelecting([folder])
            return
        }
        NSWorkspace.shared.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }
}
