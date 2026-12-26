import SwiftUI
import WorkCore

struct AgentsTab: View {
    let model: WorkModel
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
                            ForEach(rows, id: \.value.rowID) { AgentRow(row: $0, model: model, focus: $focus) }
                        }
                    }
                }
                .arrowKeys(over: model.agentRows.map { AnyHashable($0.value.rowID) }, focus: $focus)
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
    let focus: FocusState<AnyHashable?>.Binding

    private var agent: AgentPresence { row.value }
    private var isExpanded: Bool { model.expandedAgent == agent.rowID }

    var body: some View {
        PanelRow(
            title: row.item.map(StepText.title) ?? (agent.workingDirectory as NSString).lastPathComponent, line: line, extra: tokens,
            note: isExpanded || !model.preferences.showsAgentCost ? nil : agent.usage?.estimatedDollars.map(StepText.cost), noteHelp: StepText.estimateNote,
            isExpanded: isExpanded, focus: focus, id: agent.rowID, toggle: { model.toggle(agent) }
        ) {
            EmptyView()
        } detail: {
            Text(StepText.presence(agent))
            PathText(path: agent.workingDirectory)
            if agent.session != nil { UsageLine(agent: agent) }
            if let item = row.item { Button(L("Show Branch")) { model.reveal(item) }.controlSize(.small) }
        }
    }

    private var tokens: String? {
        guard model.preferences.showsAgentTokens, !isExpanded else { return nil }
        return agent.usage.map { L("%@ tokens", StepText.tokens($0.tokens.withoutCacheReads + $0.tokens.cacheRead)) }
    }

    private var line: String {
        row.item.map { "\($0.repository.name)  ·  \(agent.kind.name)" } ?? agent.kind.name
    }
}
