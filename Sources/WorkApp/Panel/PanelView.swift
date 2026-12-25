import SwiftUI
import WorkCore

struct PanelActions {
    var open: (Destination, WorkItem) -> Void = { _, _ in }
    var visit: (URL) -> Void = { _ in }
    var chooseFolder: () -> Void = {}
    var settings: () -> Void = {}
    var quit: () -> Void = {}

    enum Destination { case editor, terminal }
}

struct PanelView: View {
    static let width: CGFloat = 380
    let model: WorkModel
    let actions: PanelActions
    var now: Date?

    var body: some View {
        VStack(spacing: 0) {
            switch model.page {
            case .list: list
            case .reviewing(let item): ReviewingPage(item: item, cancel: model.cancelClose)
            case .close(let request): ClosePage(request: request, model: model)
            }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var list: some View {
        PanelHeader(model: model, actions: actions)
        if let notice = model.notice { NoticeBar(notice: notice, model: model).padding([.horizontal, .bottom], 10) }
        if !model.hasGit {
            EmptyPage(symbol: "shippingbox", title: L("Git was not found"), detail: L("Install Apple's Command Line Tools or Homebrew's Git, then open {app} again."))
        } else if model.preferences.roots.isEmpty {
            EmptyPage(
                symbol: "folder", title: L("Where is your code?"),
                detail: L("Choose the folder that holds your repositories. {app} changes nothing in them without asking you."),
                button: L("Choose Folder…"), action: actions.chooseFolder
            )
        } else if !model.hasLoaded, model.items.isEmpty {
            LoadingRows()
        } else if model.items.isEmpty, model.unattached.isEmpty {
            EmptyPage(symbol: "checkmark.circle", title: L("Nothing in progress"), detail: L("Branches with recent work or a folder of their own appear here."))
        } else {
            WorkRows(model: model, actions: actions, now: now)
        }
        PanelFooter(model: model)
    }
}

private struct PanelHeader: View {
    let model: WorkModel
    let actions: PanelActions

    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Spacer()
            if model.isRefreshing, model.hasLoaded || !model.items.isEmpty { ProgressView().controlSize(.mini).accessibilityLabel(L("Refreshing")) }
            Menu {
                Button(L("Refresh")) { Task { await model.refresh(everything: true) } }.keyboardShortcut("r")
                Button(L("Settings…"), action: actions.settings).keyboardShortcut(",")
                Divider()
                Button(L("Quit {app}"), action: actions.quit).keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.secondary)
            .accessibilityLabel(L("More"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var title: String {
        guard !model.items.isEmpty else { return AppIdentity.name }
        let count = model.attentionCount
        return count == 0 ? L("Nothing needs you now") : L(count, one: "1 branch needs you", many: "%d branches need you")
    }
}

private struct WorkRows: View {
    let model: WorkModel
    let actions: PanelActions
    let now: Date?
    @FocusState private var focus: WorkItem.ID?
    @State private var height: CGFloat = 200

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(WorkSection.allCases, id: \.self) { section in
                    let items = model.items.filter { $0.section == section }
                    if !items.isEmpty {
                        Text(StepText.section(section))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)
                            .padding(.top, section == items.first?.section && section == model.items.first?.section ? 2 : 12)
                            .padding(.bottom, 4)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(items) { item in
                            WorkRow(item: item, model: model, actions: actions, now: now ?? .now, focus: $focus)
                        }
                    }
                }
                if !model.unattached.isEmpty { LooseAgents(agents: model.unattached) }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(height, 480))
        .onKeyPress(.downArrow) { move(1) }
        .onKeyPress(.upArrow) { move(-1) }
    }

    private func move(_ step: Int) -> KeyPress.Result {
        let ids = model.items.map(\.id)
        guard !ids.isEmpty else { return .ignored }
        let index = focus.flatMap(ids.firstIndex(of:)).map { $0 + step } ?? (step > 0 ? 0 : ids.count - 1)
        focus = ids[min(max(index, 0), ids.count - 1)]
        return .handled
    }
}

private struct LooseAgents: View {
    let agents: [AgentPresence]

    var body: some View {
        Text(L("Not Tied to a Branch"))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
        ForEach(Array(agents.enumerated()), id: \.offset) { _, agent in
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: isWaiting(agent) ? StepText.symbol(.answerAgent(agent.kind, .other)) : "sparkles")
                    .foregroundStyle(isWaiting(agent) ? .orange : .secondary)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(StepText.presence(agent))
                    HStack(spacing: 0) {
                        Text((agent.workingDirectory as NSString).abbreviatingWithTildeInPath).truncationMode(.middle)
                        if let dollars = agent.usage?.estimatedDollars { Text("  ·  " + StepText.dollars(dollars)).layoutPriority(1) }
                    }
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .accessibilityElement(children: .combine)
        }
    }

    private func isWaiting(_ agent: AgentPresence) -> Bool { if case .waiting = agent.activity { true } else { false } }
}

private struct PanelFooter: View {
    let model: WorkModel

    var body: some View {
        if let text {
            Divider().padding(.horizontal, 16)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }

    private var text: String? {
        guard model.hasLoaded, !model.preferences.roots.isEmpty else { return nil }
        if !model.unreadable.isEmpty {
            return L("Could not read: %@", ListFormatter.localizedString(byJoining: model.unreadable.map(\.name)))
        }
        switch model.access {
        case .notInstalled: return L("Install GitHub's gh tool to see pull requests and checks.")
        case .signedOut: return L("Run “gh auth login” in the terminal to see pull requests and checks.")
        case .ready, nil: break
        }
        let problems = model.problems
        if problems.values.contains(.offline) { return L("GitHub could not be reached. Pull requests may be out of date.") }
        if problems.values.contains(.rateLimited) { return L("GitHub's request limit was reached. It will be tried again later.") }
        let hidden = problems.filter { $0.value == .noAccess }.keys.map(\.name).sorted()
        if !hidden.isEmpty {
            return L("The current gh account cannot see: %@", ListFormatter.localizedString(byJoining: hidden))
        }
        return problems.isEmpty ? nil : L("GitHub did not answer as expected. Pull requests may be out of date.")
    }
}

struct EmptyPage: View {
    let symbol: String
    let title: String
    let detail: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(.secondary).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let button {
                Button(button, action: action).buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 36)
        .padding(.top, 12)
        .padding(.bottom, 28)
    }
}

private struct LoadingRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(0..<3, id: \.self) { index in
                VStack(alignment: .leading, spacing: 7) {
                    Capsule().frame(width: [150, 190, 120][index], height: 10)
                    Capsule().frame(width: [210, 160, 180][index], height: 8).opacity(0.6)
                }
            }
        }
        .foregroundStyle(.quaternary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("Looking for branches"))
    }
}
