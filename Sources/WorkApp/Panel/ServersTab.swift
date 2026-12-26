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
                detail: L("Start a local server and it appears here, with its port, CPU and memory.")
            )
        } else {
            PanelList {
                ForEach(model.serverRows, id: \.value.identity) { row in
                    LinkedRow(
                        symbol: "server.rack", tint: .secondary, title: row.value.name,
                        context: model.stopRequest == row.value.identity ? L("Stop this server?") : StepText.usage(row.value.usage),
                        detail: place(row),
                        path: row.value.workingDirectory, open: row.item.map { item in { model.reveal(item) } }, focus: $focus, id: AnyHashable(row.value.identity)
                    ) {
                        if model.stopRequest != row.value.identity {
                            ForEach(row.value.ports.prefix(1), id: \.self) { PortButton(server: row.value, port: $0, visit: actions.visit) }
                        }
                        StopControl(server: row.value, model: model)
                    }
                }
            }
            .arrowKeys(over: model.serverRows.map { AnyHashable($0.value.identity) }, focus: $focus)
        }
    }

    private func place(_ row: WorkModel.Linked<LocalServer>) -> [String] {
        guard let item = row.item else { return [(row.value.workingDirectory as NSString).abbreviatingWithTildeInPath] }
        return [item.repository.name, StepText.title(item)]
    }
}
