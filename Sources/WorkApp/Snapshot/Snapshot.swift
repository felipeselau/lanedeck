import AppKit
import SwiftUI
import WorkCore

@MainActor
enum Snapshot {
    private struct Scene {
        var name: String
        var prepare: (WorkModel, SampleSource) async -> Void = { _, _ in }
        var loads = true
        var isSettings = false
        var newVersion: String?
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
            source.problem = .signedOut
            await model.refresh(everything: true)
        },
        Scene(name: "agents") { model, _ in model.tab = .agents },
        Scene(name: "panel-closed") { model, source in
            source.denied = ["/Users/you/Desktop"]
            await model.refresh(everything: true)
            model.groups.prefix(2).forEach(model.toggle)
        },
        Scene(name: "period-hidden") { model, source in
            source.states += SampleWork.older
            await model.refresh(everything: true)
            model.preferences.offersPersonalFolders = false
            model.period = .today
            model.shown.forEach { if model.isOpen($0) { model.toggle($0) } }
        },
        Scene(name: "period-others") { model, source in
            source.states += SampleWork.older
            await model.refresh(everything: true)
            model.preferences.offersPersonalFolders = false
            model.shown.forEach { if model.isOpen($0) { model.toggle($0) } }
            model.toggleOthers()
        },
        Scene(name: "unchecked") { model, source in
            source.areAgentsRead = false
            source.problem = .offline
            source.agents = []
            source.states = Array(source.states.dropFirst())
            await model.rootsChanged()
        },
        Scene(name: "agents-stopped") { model, source in
            source.agents[1].activity = .failed
            await model.refreshActivity()
            model.tab = .agents
        },
        Scene(name: "waiting-loose") { model, source in
            source.agents[2].activity = .waiting(.permission)
            source.agents[3].activity = .waiting(.input)
            await model.refreshActivity()
        },
        Scene(name: "agents-working-open") { model, _ in
            model.tab = .agents
            model.expandedAgent = model.agentRows.first { $0.value.activity == .working }?.value.rowID
        },
        Scene(name: "agent-moved") { model, source in
            source.canOpen = false
            if let agent = model.agentRows.first?.value { await model.open(agent) }
        },
        Scene(name: "panel-done") { model, _ in model.expanded = model.items.first { $0.nextStep == .close }?.id },
        Scene(name: "all-hidden") { model, _ in for group in model.groups { await model.hide(group.repository) } },
        Scene(name: "period-empty") { model, source in
            source.states = source.states.suffix(1)
            source.agents = []
            source.servers = []
            model.preferences.offersPersonalFolders = false
            await model.refresh(everything: true)
        },
        Scene(name: "paths-repositories") { model, _ in model.preferences.showsRepositoryPath = true },
        Scene(name: "paths-servers") { model, _ in
            model.preferences.showsServerPath = true
            model.tab = .servers
        },
        Scene(name: "tokens-agents") { model, _ in
            model.preferences.showsAgentTokens = true
            model.tab = .agents
        },
        Scene(name: "off-servers") { model, _ in
            turnOff(model)
            model.tab = .servers
        },
        Scene(name: "off-servers-open") { model, _ in
            turnOff(model)
            model.tab = .servers
            model.expandedServer = model.serverRows.first?.value.identity
        },
        Scene(name: "off-agents") { model, _ in
            turnOff(model)
            model.tab = .agents
        },
        Scene(name: "servers") { model, _ in model.tab = .servers },
        Scene(name: "agents-open") { model, _ in
            model.tab = .agents
            model.expandedAgent = model.agentRows.first?.value.rowID
        },
        Scene(name: "panel-inactive") { model, _ in
            model.period = .always
            if let group = model.groups.first(where: { !$0.inactive.isEmpty }) { model.toggleInactive(group) }
        },
        Scene(name: "servers-open") { model, _ in
            model.tab = .servers
            model.expandedServer = model.serverRows.first?.value.identity
        },
        Scene(name: "servers-stop") { model, _ in
            model.tab = .servers
            model.expandedServer = model.serverRows.first?.value.identity
            model.stopRequest = model.serverRows.first?.value.identity
        },
        Scene(name: "empty") { model, source in
            source.states = []
            source.agents = []
            source.servers = []
            await model.refresh(everything: true)
        },
        Scene(name: "empty-agents") { model, source in
            source.agents = []
            await model.refreshActivity()
            model.tab = .agents
        },
        Scene(name: "empty-servers") { model, source in
            source.servers = []
            await model.refreshActivity()
            model.tab = .servers
        },
        Scene(name: "welcome") { model, _ in model.isWelcoming = true },
        Scene(name: "welcome-loading", prepare: { model, _ in model.isWelcoming = true }, loads: false),
        Scene(name: "new-version", newVersion: "1.2.0"),
        Scene(name: "loading", loads: false),
        Scene(name: "settings", isSettings: true),
    ]

    private static func turnOff(_ model: WorkModel) {
        model.preferences.showsServerRepository = false
        model.preferences.showsServerService = false
        model.preferences.showsAgentCost = false
    }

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
        if scene.isSettings { store.set(["/Volumes/Work"], forKey: "roots") }
        let source = SampleWork.source()
        let model = WorkModel(source: source, preferences: Preferences(store: store), clock: { SampleWork.now }, calendar: SampleWork.calendar)
        if scene.loads { await model.refresh(everything: true) }
        await scene.prepare(model, source)
        model.preferences.latestVersion = scene.newVersion
        let companions = Companions(notifier: Notifier(isRehearsal: true), updates: AppUpdate(preferences: model.preferences, current: "1.0"))
        let isDark = look == .darkAqua
        let content = Group {
            if scene.isSettings {
                SettingsView(model: model, login: LoginItem(isRehearsal: true), companions: companions, addFolder: {}, height: 1420)
            } else {
                PanelView(model: model, companions: companions, actions: PanelActions(), now: SampleWork.now)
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
