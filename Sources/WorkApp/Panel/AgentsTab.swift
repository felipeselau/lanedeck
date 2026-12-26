import SwiftUI
import WorkCore

struct AgentsTab: View {
    let model: WorkModel
    let actions: PanelActions
    @FocusState private var focus: AnyHashable?

    var body: some View {
        if !model.hasReadAgents {
            LoadingRows()
        } else if model.agentRows.isEmpty {
            EmptyPage(
                symbol: "sparkles", title: L("No agent is open"),
                detail: L("Sessions of Claude Code, Codex, Cursor, OpenCode and Gemini appear here, with the branch each one is on.")
            )
        } else {
            ScrollViewReader { reader in
                PanelList {
                    ForEach(AgentGroup.allCases, id: \.self) { group in
                        let rows = model.agentRows.filter { $0.value.group == group }
                        if !rows.isEmpty {
                            GroupTitle(text: title(group))
                            ForEach(rows, id: \.value.rowID) { AgentRow(row: $0, model: model, actions: RowActions(model: model, actions: actions).of($0), focus: $focus) }
                        }
                    }
                }
                .listKeys(over: model.agentRows.map { AnyHashable($0.value.rowID) }, focus: $focus) { id in
                    model.agentRows.first { AnyHashable($0.value.rowID) == id }.map(RowActions(model: model, actions: actions).of) ?? []
                }
                .onReveal(model, reader: reader, focus: $focus)
            }
        }
    }

    private func title(_ group: AgentGroup) -> String {
        switch group {
        case .waiting: L("Waiting for You")
        case .working: L("Working")
        case .failed: L("Stopped with an Error")
        case .stopped: L("Stopped")
        case .unknown: L("Open, No Known Activity")
        }
    }
}

private struct AgentRow: View {
    let row: WorkModel.Linked<AgentPresence>
    let model: WorkModel
    let actions: [RowAction]
    let focus: FocusState<AnyHashable?>.Binding

    private var agent: AgentPresence { row.value }
    private var isExpanded: Bool { model.expandedAgent == agent.rowID }

    var body: some View {
        PanelRow(
            title: row.item.map(StepText.title) ?? (agent.workingDirectory as NSString).lastPathComponent, line: line, extra: extra,
            note: hasButton ? nil : cost, noteHelp: StepText.estimateNote,
            isExpanded: isExpanded, focus: focus, id: agent.rowID, actions: actions, toggle: { model.toggle(agent) }
        ) {
            if hasButton { AgentPlace(agent: agent, model: model) }
        } detail: {
            Text(StepText.presence(agent))
            AgentPlace(agent: agent, model: model)
            PathText(path: agent.workingDirectory)
            if agent.session != nil { UsageLine(agent: agent) }
            if let item = row.item { Button(L("Show Branch")) { model.reveal(item) }.controlSize(.small) }
        }
    }

    private var hasButton: Bool {
        guard agent.isWaiting, !isExpanded, case .app = agent.host else { return false }
        return true
    }

    private var cost: String? {
        isExpanded || !model.preferences.showsAgentCost ? nil : agent.usage?.estimatedDollars.map(StepText.cost)
    }

    private var extra: String? {
        let parts = [hasButton ? cost : nil, tokens].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }

    private var tokens: String? {
        guard model.preferences.showsAgentTokens, !isExpanded else { return nil }
        return agent.usage.map { L("%@ tokens", StepText.tokens($0.tokens.withoutCacheReads + $0.tokens.cacheRead)) }
    }

    private var line: String {
        row.item.map { "\($0.repository.name)  ·  \(agent.kind.name)" } ?? agent.kind.name
    }
}
