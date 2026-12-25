import AppKit
import SwiftUI
import WorkCore

@MainActor
enum Snapshot {
    private struct Scene {
        var name: String
        var prepare: (WorkModel, SampleSource) async -> Void = { _, _ in }
        var hasRoots = true
        var loads = true
        var isSettings = false
    }

    private static let scenes = [
        Scene(name: "panel"),
        Scene(name: "panel-open") { model, _ in model.expanded = model.items.first?.id },
        Scene(name: "panel-stop") { model, _ in
            model.expanded = model.items.first?.id
            model.stopRequest = model.items.first?.servers.first?.identity
        },
        Scene(name: "close") { model, _ in
            if let item = model.items.first(where: { $0.branch.name == "search-filters" }) { await model.askToClose(item) }
        },
        Scene(name: "close-blocked") { model, source in
            source.reviews = [SampleWork.blocked]
            if let item = model.items.first(where: { $0.branch.name == "search-filters" }) { await model.askToClose(item) }
        },
        Scene(name: "signed-out") { model, source in
            source.gitHubAccess = .signedOut
            await model.refresh(everything: true)
        },
        Scene(name: "first-run", hasRoots: false),
        Scene(name: "empty") { model, source in
            source.states = []
            await model.refresh(everything: true)
        },
        Scene(name: "loading", loads: false),
        Scene(name: "settings", isSettings: true),
    ]

    static func export(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var isDone = false
        Task {
            for language in ["pt-BR", "en"] {
                L10n.use(language)
                for look in [NSAppearance.Name.aqua, .darkAqua] {
                    for scene in scenes {
                        let name = "\(scene.name)-\(look == .aqua ? "light" : "dark")-\(language).png"
                        await render(scene, look: look, language: language, to: folder.appendingPathComponent(name))
                    }
                }
            }
            isDone = true
        }
        while !isDone { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
    }

    private static func render(_ scene: Scene, look: NSAppearance.Name, language: String, to url: URL) async {
        let suite = "snapshot-\(UUID().uuidString)"
        guard let store = UserDefaults(suiteName: suite) else { return }
        defer { store.removePersistentDomain(forName: suite) }
        if scene.hasRoots { store.set(["/Users/you/code"], forKey: "roots") }
        let source = SampleWork.source()
        let model = WorkModel(source: source, preferences: Preferences(store: store))
        if scene.loads { await model.refresh(everything: true) }
        await scene.prepare(model, source)
        let isDark = look == .darkAqua
        let content = Group {
            if scene.isSettings {
                SettingsView(model: model, login: LoginItem(isRehearsal: true), addFolder: {})
            } else {
                PanelView(model: model, actions: PanelActions(), now: SampleWork.now)
                    .background(isDark ? Color(white: 0.16) : Color(white: 0.965))
            }
        }
        .environment(\.locale, Locale(identifier: language))
        .environment(\.colorScheme, isDark ? .dark : .light)
        .environment(\.controlActiveState, .key)
        let hosting = NSHostingView(rootView: content)
        hosting.appearance = NSAppearance(named: look)
        let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.appearance = hosting.appearance
        window.contentView = hosting
        for _ in 0..<4 {
            window.setContentSize(hosting.fittingSize)
            hosting.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(25))
        }
        write(hosting, to: url)
        window.contentView = nil
    }

    private static func write(_ view: NSView, to url: URL) {
        let size = view.bounds.size
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return }
        bitmap.size = size
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: url)
    }
}
