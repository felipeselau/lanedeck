import SwiftUI
import WorkCore

struct RowAction: Identifiable {
    let title: String
    var key: KeyboardShortcut?
    var isDestructive = false
    let run: () -> Void

    var id: String { title }
}

extension View {
    func rowActions(_ actions: [RowAction]) -> some View {
        contextMenu {
            ForEach(actions) { action in
                Button(action.title, role: action.isDestructive ? .destructive : nil, action: action.run).keyboardShortcut(action.key)
            }
        }
    }

    func spokenActions(_ actions: [RowAction]) -> some View {
        accessibilityActions { ForEach(actions) { action in Button(action.title, action: action.run) } }
    }
}

@MainActor
struct RowActions {
    let model: WorkModel
    let actions: PanelActions

    func of(_ item: WorkItem) -> [RowAction] {
        var found: [RowAction] = []
        if let agent = item.agents.min(by: { $0.rank < $1.rank }) { found += open(agent) }
        if item.branch.worktree != nil {
            found.append(RowAction(title: L("Open this folder in the editor"), key: .init("e")) { actions.open(.editor, item) })
            found.append(RowAction(title: L("New terminal here"), key: .init("t")) { actions.open(.terminal, item) })
        }
        if let link = item.gitHubLink { found.append(RowAction(title: StepText.title(link), key: .init("g")) { actions.visit(link.url) }) }
        for (index, server) in ServerList.withoutHelpers(item.servers).enumerated() {
            found += visit(server, key: index == 0 ? "o" : nil)
            found += stop(server, key: index == 0 ? "k" : nil) { model.expanded = item.id }
        }
        if item.nextStep == .close {
            found.append(RowAction(title: L("Remove Folder…"), key: .init(.delete), isDestructive: true) { Task { await model.askToClose(item) } })
        }
        return found
    }

    func of(_ row: WorkModel.Linked<AgentPresence>) -> [RowAction] { open(row.value) + branch(row.item) }

    func of(_ row: WorkModel.Linked<LocalServer>) -> [RowAction] {
        visit(row.value, key: "o") + branch(row.item) + stop(row.value, key: "k") { model.expandedServer = row.value.identity }
    }

    func of(_ group: RepositoryGroup) -> [RowAction] {
        [
            RowAction(title: L("Show in Finder"), key: .init("f")) {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: group.repository.folder)])
            },
            RowAction(title: L("Hide This Repository"), key: .init("h", modifiers: [.command, .shift])) {
                Task { await model.hide(group.repository) }
            },
        ]
    }

    private func open(_ agent: AgentPresence) -> [RowAction] {
        guard case .app(let app) = agent.host else { return [] }
        return [RowAction(title: L("Open %@", app.name), key: .init(.return)) { Task { await model.open(agent) } }]
    }

    private func branch(_ item: WorkItem?) -> [RowAction] {
        item.map { item in [RowAction(title: L("Show Branch"), key: .init("b")) { model.reveal(item) }] } ?? []
    }

    private func visit(_ server: LocalServer, key: KeyEquivalent?) -> [RowAction] {
        guard let port = server.ports.first, let url = server.address(port: port) else { return [] }
        return [RowAction(title: L("Open %@ in the browser", "localhost:\(port)"), key: key.map { .init($0) }) { actions.visit(url) }]
    }

    private func stop(_ server: LocalServer, key: KeyEquivalent?, show: @escaping () -> Void) -> [RowAction] {
        guard !model.stopping.contains(server.identity) else { return [] }
        let key = key.map { KeyboardShortcut($0) }
        guard model.stopRequest == server.identity else {
            return [RowAction(title: L("Stop %@…", server.name), key: key) {
                show()
                model.stopRequest = server.identity
            }]
        }
        return [
            RowAction(title: L("Stop %@ now", server.name), key: key, isDestructive: true) { Task { await model.stop(server) } },
            RowAction(title: L("Leave It Running")) { model.stopRequest = nil },
        ]
    }
}

struct AgentPlace: View {
    let agent: AgentPresence
    let model: WorkModel

    var body: some View {
        switch agent.host {
        case .app(let app):
            Button(L("Open %@", app.name)) { Task { await model.open(agent) } }
                .controlSize(.small)
                .help(L("Brings %@ to the front. You choose the window or tab.", app.name))
        case .session(let name): note(L("Runs in %@. It cannot be opened from here.", name))
        case .unknown, nil: note(L("The app it runs in was not found."))
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
    }
}
