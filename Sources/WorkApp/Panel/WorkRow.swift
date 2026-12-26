import SwiftUI
import WorkCore

struct WorkRow: View {
    let item: WorkItem
    let model: WorkModel
    let actions: PanelActions
    let now: Date
    var needsYou = false
    let focus: FocusState<AnyHashable?>.Binding

    private var isExpanded: Bool { model.expanded == item.id }

    var body: some View {
        PanelRow(
            title: StepText.title(item), context: needsYou ? item.repository.name : nil, line: StepText.sentence(item),
            isExpanded: isExpanded, focus: focus, id: item.id, toggle: { model.toggle(item) }
        ) {
            if needsYou {
                Button(isExpanded ? L("Hide") : L("See")) { model.toggle(item) }.controlSize(.small).accessibilityHidden(true)
            }
        } detail: {
            WorkDetail(item: item, model: model, actions: actions, now: now)
        }
    }
}

private struct WorkDetail: View {
    let item: WorkItem
    let model: WorkModel
    let actions: PanelActions
    let now: Date

    var body: some View {
        Group {
            Text((StepText.facts(item) + [StepText.age(item.lastActivity, now: now)]).joined(separator: "  ·  "))
                .fixedSize(horizontal: false, vertical: true)
            if !item.branch.lastSubject.isEmpty {
                Text(item.branch.lastSubject).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            if case .fixChecks(let names) = item.nextStep, names.count > 1 {
                Text(names.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(2)
            }
            if let path = item.branch.worktree?.path { PathText(path: path) }
            if item.agents.count > 1 || item.agents.contains(where: { !StepText.sentence(item).hasPrefix($0.kind.name) }) {
                ForEach(Array(item.agents.enumerated()), id: \.offset) { Text(StepText.presence($0.element)) }
            }
            ForEach(Array(item.agents.filter { $0.session != nil }.enumerated()), id: \.offset) { UsageLine(agent: $0.element) }
            ForEach(ServerList.withoutHelpers(item.servers)) { ServerLine(server: $0, model: model, visit: actions.visit) }
            HStack(spacing: 6) {
                if item.branch.worktree != nil {
                    Button(L("Editor")) { actions.open(.editor, item) }.help(L("Open this folder in the editor"))
                    Button(L("Terminal")) { actions.open(.terminal, item) }.help(L("Open this folder in the terminal"))
                }
                if let link = item.gitHubLink { Button(title(link)) { actions.visit(link.url) }.help(link.url.absoluteString) }
                Spacer(minLength: 0)
                if item.nextStep == .close {
                    Button(L("Remove Folder…")) { Task { await model.askToClose(item) } }.help(L("Remove this branch's folder"))
                }
            }
            .controlSize(.small)
        }
    }

    private func title(_ link: WorkItem.GitHubLink) -> String {
        switch link {
        case .pullRequest(let number, _): L("Pull Request #%@", String(number))
        case .newPullRequest: L("Create Pull Request")
        case .branch: L("GitHub")
        }
    }
}

struct UsageLine: View {
    let agent: AgentPresence

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let usage = agent.usage {
                Text(usage.estimatedDollars.map { StepText.cost($0) } ?? L("Cost unavailable"))
                Text(tokens(usage.tokens)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("Token use unavailable")).foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .help(StepText.estimateNote)
        .accessibilityElement(children: .combine)
    }

    private func tokens(_ usage: TokenUsage) -> String {
        [
            L("Input %@", StepText.tokens(usage.input)), L("output %@", StepText.tokens(usage.output)),
            L("cache written %@", StepText.tokens(usage.cacheWrite5m + usage.cacheWrite1h)),
            L("cache read %@", StepText.tokens(usage.cacheRead)),
        ].joined(separator: ", ")
    }
}

private struct ServerLine: View {
    let server: LocalServer
    let model: WorkModel
    let visit: (URL) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(server.name).fontWeight(.medium)
            ServerDetail(server: server, model: model, visit: visit)
        }
    }
}

struct ServerDetail: View {
    let server: LocalServer
    let model: WorkModel
    let visit: (URL) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    ForEach(server.ports.prefix(3), id: \.self) { port in
                        Button("localhost:\(String(port))") { server.address(port: port).map(visit) }.buttonStyle(.link)
                    }
                }
                .lineLimit(1)
                Text(model.stopRequest == server.identity ? L("Stop this server?") : StepText.usage(server.usage))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            StopControl(server: server, model: model)
        }
    }
}

struct StopControl: View {
    let server: LocalServer
    let model: WorkModel

    var body: some View { controls.controlSize(.small) }

    private var asks: Bool { model.stopRequest == server.identity }

    @ViewBuilder
    private var controls: some View {
        if model.stopping.contains(server.identity) {
            ProgressView().accessibilityLabel(L("Stopping"))
        } else if asks {
            Button(L("Cancel")) { model.stopRequest = nil }
            Button(L("Stop"), role: .destructive) { Task { await model.stop(server) } }.buttonStyle(.borderedProminent).tint(.red)
        } else {
            Button(L("Stop…")) { model.stopRequest = server.identity }
        }
    }
}
