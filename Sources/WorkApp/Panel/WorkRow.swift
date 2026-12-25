import SwiftUI
import WorkCore

struct WorkRow: View {
    let item: WorkItem
    let model: WorkModel
    let actions: PanelActions
    let now: Date
    var focus: FocusState<WorkItem.ID?>.Binding
    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var isExpanded: Bool { model.expanded == item.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Button(action: toggle) { summary }
                    .buttonStyle(.plain)
                    .focused(focus, equals: item.id)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(spoken)
                    .accessibilityValue(isExpanded ? L("Expanded") : L("Collapsed"))
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, toggle)
                if let dollars = item.agentUsage?.estimatedDollars {
                    Text(StepText.dollars(dollars)).font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                        .help(L("An estimate from the API list price, not a bill. With a subscription you are not charged this amount."))
                }
                if let server = item.servers.first, let port = server.ports.first { PortButton(server: server, port: port, visit: actions.visit) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            if isExpanded {
                WorkDetail(item: item, model: model, actions: actions)
                    .padding(.leading, 36)
                    .padding(.trailing, 10)
                    .padding(.bottom, 10)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.primary.opacity(isExpanded ? 0.07 : isHovered ? 0.05 : 0))
        }
        .onHover { isHovered = $0 }
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: StepText.symbol(item.nextStep))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(StepText.title(item)).fontWeight(.semibold).truncationMode(.middle).layoutPriority(1)
                    Text(item.repository.name).foregroundStyle(.secondary).truncationMode(.tail)
                }
                .lineLimit(1)
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    Text(StepText.sentence(item)).foregroundStyle(.primary)
                    Text(([""] + StepText.facts(item) + [StepText.age(item.lastActivity, now: now)]).joined(separator: "  ·  "))
                        .foregroundStyle(.secondary)
                }
                .font(.subheadline)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    private var tint: Color {
        switch item.nextStep {
        case .fixChecks, .resolveConflicts: .red
        case .answerAgent, .finishOperation, .answerReview, .updateBranch: .orange
        case .merge: .green
        default: .secondary
        }
    }

    private var spoken: String {
        ([StepText.title(item), item.repository.name, StepText.sentence(item)] + StepText.facts(item)
            + item.servers.flatMap { server in server.ports.map { L("%@ on port %@", server.name, String($0)) } }).joined(separator: ", ")
    }

    private func toggle() {
        withAnimation(reducesMotion ? nil : .snappy(duration: 0.2)) { model.expanded = isExpanded ? nil : item.id }
    }
}

private struct PortButton: View {
    let server: LocalServer
    let port: Int
    let visit: (URL) -> Void

    var body: some View {
        Button { server.address(port: port).map(visit) } label: {
            Text(verbatim: ":\(port)").font(.subheadline.monospacedDigit().weight(.medium))
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .help(L("Open %@ in the browser", "localhost:\(port)"))
        .accessibilityLabel(L("Open %@ in the browser", "localhost:\(port)"))
    }
}

private struct WorkDetail: View {
    let item: WorkItem
    let model: WorkModel
    let actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !item.branch.lastSubject.isEmpty {
                Text(item.branch.lastSubject).foregroundStyle(.secondary).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            if case .fixChecks(let names) = item.nextStep, names.count > 1 {
                Text(names.joined(separator: ", ")).foregroundStyle(.secondary).lineLimit(2)
            }
            if let path = item.branch.worktree?.path {
                Text((path as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).help(path).textSelection(.enabled)
            }
            if item.agents.count > 1 || item.agents.contains(where: { !StepText.sentence(item).hasPrefix($0.kind.name) }) {
                ForEach(Array(item.agents.enumerated()), id: \.offset) { Label(StepText.presence($0.element), systemImage: "sparkles") }
            }
            ForEach(Array(item.agents.filter { $0.session != nil }.enumerated()), id: \.offset) { UsageLine(agent: $0.element) }
            ForEach(item.servers) { ServerLine(server: $0, model: model, visit: actions.visit) }
            HStack(spacing: 6) {
                if item.branch.worktree != nil {
                    Button(L("Editor")) { actions.open(.editor, item) }.help(L("Open this folder in the editor"))
                    Button(L("Terminal")) { actions.open(.terminal, item) }.help(L("Open this folder in the terminal"))
                }
                if let link = item.gitHubLink { Button(title(link)) { actions.visit(link.url) }.help(link.url.absoluteString) }
                Spacer(minLength: 0)
                if item.nextStep == .close {
                    Button(L("Close…")) { Task { await model.askToClose(item) } }.help(L("Remove this branch's folder"))
                }
            }
            .controlSize(.small)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func title(_ link: WorkItem.GitHubLink) -> String {
        switch link {
        case .pullRequest(let number, _): L("Pull Request #%@", String(number))
        case .newPullRequest: L("Create Pull Request")
        case .branch: L("GitHub")
        }
    }
}

private struct UsageLine: View {
    let agent: AgentPresence

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let usage = agent.usage {
                Text(usage.estimatedDollars.map { L("%@ at API prices", StepText.dollars($0)) } ?? L("Cost unavailable"))
                Text(tokens(usage.tokens)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(L("Token use unavailable")).foregroundStyle(.secondary)
            }
        }
        .monospacedDigit()
        .help(L("An estimate from the API list price, not a bill. With a subscription you are not charged this amount."))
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
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(server.name).fontWeight(.medium)
                    ForEach(server.ports.prefix(3), id: \.self) { port in
                        Button("localhost:\(String(port))") { server.address(port: port).map(visit) }.buttonStyle(.link)
                    }
                }
                .lineLimit(1)
                Text(asks ? L("Stop this server?") : StepText.usage(server.usage))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            controls.controlSize(.small)
        }
    }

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
