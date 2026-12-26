import SwiftUI
import WorkCore

struct ServersTab: View {
    let model: WorkModel
    let actions: PanelActions
    @FocusState private var focus: AnyHashable?

    var body: some View {
        if !model.hasReadServers {
            LoadingRows()
        } else if model.serverRows.isEmpty {
            EmptyPage(
                symbol: "server.rack", title: L("No server is open"),
                detail: L("Start a local server and it appears here, with its project, branch and port.")
            )
        } else {
            PanelList {
                section(L("From Your Projects"), model.serverRows.filter { $0.item != nil })
                section(L("Others on This Mac"), model.serverRows.filter { $0.item == nil })
            }
            .arrowKeys(over: model.serverRows.map { AnyHashable($0.value.identity) }, focus: $focus)
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [WorkModel.Linked<LocalServer>]) -> some View {
        if !rows.isEmpty {
            GroupTitle(text: title)
            ForEach(rows, id: \.value.identity) { ServerRow(row: $0, model: model, actions: actions, focus: $focus) }
        }
    }
}

private struct ServerRow: View {
    let row: WorkModel.Linked<LocalServer>
    let model: WorkModel
    let actions: PanelActions
    let focus: FocusState<AnyHashable?>.Binding

    private var server: LocalServer { row.value }

    var body: some View {
        PanelRow(
            title: row.item?.repository.name ?? server.name, line: line, isExpanded: model.expandedServer == server.identity,
            focus: focus, id: server.identity, toggle: { model.toggle(server) }
        ) {
            if row.item != nil, let port = server.ports.first {
                Button(L("Open")) { server.address(port: port).map(actions.visit) }
                    .controlSize(.small)
                    .help(L("Open %@ in the browser", "localhost:\(port)"))
                    .accessibilityLabel(L("Open %@ in the browser", "localhost:\(port)"))
            }
        } detail: {
            ServerDetail(server: server, model: model, visit: actions.visit)
            PathText(path: server.workingDirectory)
            if let item = row.item { Button(L("Show Branch")) { model.reveal(item) }.controlSize(.small) }
        }
    }

    private var line: String {
        let port = server.ports.first.map { L("port %@", String($0)) }
        return (row.item.map { [StepText.title($0), server.name] } ?? []).appending(port).joined(separator: "  ·  ")
    }
}

private extension [String] {
    func appending(_ part: String?) -> [String] { part.map { self + [$0] } ?? self }
}
