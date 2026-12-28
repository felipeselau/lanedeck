import AppKit
import SwiftUI
import WorkCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model: WorkModel
    private let companions: Companions
    private let login = LoginItem()
    private var panel: PanelController?
    private var settingsWindow: NSWindow?

    override init() {
        let preferences = Preferences()
        model = WorkModel(source: MacSource(), preferences: preferences)
        companions = Companions(notifier: Notifier(), updates: AppUpdate(preferences: preferences))
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make()
        panel = PanelController(model: model, companions: companions, actions: PanelActions(
            open: { [weak self] in self?.open($0, $1) },
            visit: { [weak self] url in
                self?.panel?.close()
                NSWorkspace.shared.open(url)
            },
            chooseFolder: { [weak self] in self?.chooseFolder() },
            includePersonalFolders: { [weak self] in Task { await self?.model.includePersonalFolders(true) } },
            settings: { [weak self] in self?.showSettings() },
            start: { [weak self] in
                self?.model.finishWelcome()
                Task { await self?.companions.updates.check() }
            },
            quit: { NSApp.terminate(nil) }
        ))
        companions.notifier.open = { [weak self] target in
            self?.panel?.show()
            Task { await self?.model.show(target) }
        }
        model.alert = { [companions] in companions.notifier.apply($0) }
        model.isWelcoming = !model.preferences.hasSeenWelcome
        login.refresh()
        let isFirst = !model.preferences.hasOpened
        model.preferences.hasOpened = true
        guard Opening.showsPanel(isFirst: isFirst, isByLogin: Opening.isByLogin, opensAtLogin: login.isOn) else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            panel?.show()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        panel?.show()
        return false
    }

    private func open(_ destination: PanelActions.Destination, _ item: WorkItem) {
        guard let path = item.branch.worktree?.path else { return }
        panel?.close()
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        switch destination {
        case .editor: OpenIn.open(folder, with: OpenIn.chosen(model.preferences.editor, from: OpenIn.editors))
        case .terminal: OpenIn.open(folder, with: OpenIn.chosen(model.preferences.terminal, from: OpenIn.terminals))
        }
    }

    private func chooseFolder() {
        panel?.close()
        let chooser = NSOpenPanel()
        chooser.canChooseFiles = false
        chooser.canChooseDirectories = true
        chooser.allowsMultipleSelection = true
        chooser.prompt = L("Choose")
        chooser.message = L("Choose a folder that holds repositories.")
        NSApp.activate(ignoringOtherApps: true)
        guard chooser.runModal() == .OK else { return }
        model.preferences.addRoots(chooser.urls)
        Task { await model.rootsChanged() }
        if settingsWindow?.isVisible != true { panel?.show() }
    }

    private func introduce() {
        settingsWindow?.close()
        model.isWelcoming = true
        panel?.show()
    }

    private func showSettings() {
        panel?.close()
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: SettingsView(
                    model: model, login: login, companions: companions, addFolder: { [weak self] in self?.chooseFolder() },
                    introduce: { [weak self] in self?.introduce() }
                )
            ))
            window.title = L("{app} Settings")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.setAccessibilitySubrole(.dialog)
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
