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
            PanelList {
                ForEach(model.agentRows, id: \.value.rowID) { row in
                    LinkedRow(
                        symbol: row.value.isWaiting ? StepText.symbol(.answerAgent(row.value.kind, .other)) : symbol(row.value.activity),
                        tint: row.value.isWaiting ? .orange : .secondary, title: StepText.presence(row.value), context: nil,
                        detail: place(row), note: row.value.usage?.estimatedDollars.map(StepText.dollars), noteHelp: StepText.estimateNote,
                        path: row.value.workingDirectory, open: row.item.map { item in { model.reveal(item) } },
                        focus: $focus, id: row.value.rowID
                    ) {
                        EmptyView()
                    }
                }
            }
            .arrowKeys(over: model.agentRows.map { AnyHashable($0.value.rowID) }, focus: $focus)
        }
    }

    private func symbol(_ activity: AgentActivity) -> String {
        switch activity {
        case .idle: "moon.zzz"
        case .open: "circle.dotted"
        default: "sparkles"
        }
    }

    private func place(_ row: WorkModel.Linked<AgentPresence>) -> [String] {
        let folder = (row.value.workingDirectory as NSString).abbreviatingWithTildeInPath
        guard let item = row.item else { return [folder] }
        var parts = [item.repository.name, StepText.title(item)]
        if let worktree = item.branch.worktree, !worktree.isMain { parts.append((worktree.path as NSString).lastPathComponent) }
        return parts
    }
}
