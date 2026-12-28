import SwiftUI
import WorkCore

struct PanelActions {
    var open: (Destination, WorkItem) -> Void = { _, _ in }
    var visit: (URL) -> Void = { _ in }
    var chooseFolder: () -> Void = {}
    var includePersonalFolders: () -> Void = {}
    var settings: () -> Void = {}
    var start: () -> Void = {}
    var quit: () -> Void = {}

    enum Destination { case editor, terminal }
}

struct PanelView: View {
    static let width: CGFloat = 380
    let model: WorkModel
    let companions: Companions
    let actions: PanelActions
    var now: Date?

    var body: some View {
        VStack(spacing: 0) {
            if model.isWelcoming { WelcomePage(model: model, companions: companions, actions: actions) } else { page }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var page: some View {
        switch model.page {
        case .list: list
        case .reviewing(let item): ReviewingPage(item: item, cancel: model.cancelClose)
        case .close(let request): ClosePage(request: request, model: model)
        }
    }

    @ViewBuilder
    private var list: some View {
        PanelHeader(model: model, actions: actions)
        if let notice = model.notice { NoticeBar(notice: notice, model: model).padding([.horizontal, .bottom], 10) }
        if model.hasGit {
            TabBar(model: model)
            switch model.tab {
            case .repositories: RepositoriesTab(model: model, actions: actions, now: now ?? .now)
            case .agents: AgentsTab(model: model, actions: actions)
            case .servers: ServersTab(model: model, actions: actions)
            }
        } else {
            EmptyPage(symbol: "shippingbox", title: L("Git was not found"), detail: L("Install Apple's Command Line Tools or Homebrew's Git, then open {app} again."))
        }
        PanelFooter(model: model)
        UpdateBar(updates: companions.updates, visit: actions.visit)
    }
}

private struct PanelHeader: View {
    let model: WorkModel
    let actions: PanelActions

    var body: some View {
        HStack(spacing: 8) {
            if model.attentionCount > 0, model.tab != .repositories {
                Button(action: model.revealAttention) {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                        Text(StepText.attention(model)).font(.headline)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Show what needs you"))
            } else {
                Text(model.attentionCount == 0 && model.hasLoaded ? StepText.attention(model) : AppIdentity.name).font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            if model.isRefreshing { ProgressView().controlSize(.mini).accessibilityLabel(L("Refreshing")) }
            Menu {
                Button(L("Refresh")) { Task { await model.refresh(everything: true) } }.keyboardShortcut("r")
                Button(L("Settings…"), action: actions.settings).keyboardShortcut(",")
                if let page = Feedback.page() { Button(L("Send Feedback…")) { actions.visit(page) } }
                Divider()
                Button(L("Quit {app}"), action: actions.quit).keyboardShortcut("q")
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 15))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.quiet)
            .accessibilityLabel(L("More"))
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }
}

private struct TabBar: View {
    @Bindable var model: WorkModel

    var body: some View {
        Picker(L("View"), selection: $model.tab) {
            ForEach(WorkModel.Tab.allCases, id: \.self) { Text(title($0)).tag($0) }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .controlSize(.large)
        .padding(.horizontal, 14)
        .padding(.bottom, 8)
        .background {
            ForEach(WorkModel.Tab.allCases, id: \.self) { tab in
                Button("") { model.tab = tab }.keyboardShortcut(KeyEquivalent(Character(String(tab.rawValue + 1))))
            }
            .opacity(0)
            .accessibilityHidden(true)
        }
    }

    private func title(_ tab: WorkModel.Tab) -> String {
        switch tab {
        case .repositories: L("Repositories")
        case .agents: L("Agents")
        case .servers: L("Servers")
        }
    }
}

private struct PanelFooter: View {
    let model: WorkModel

    var body: some View {
        if let text {
            Divider().padding(.horizontal, 16)
            Text(text)
                .font(.caption)
                .foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
        }
    }

    private var text: String? {
        guard model.hasLoaded, model.tab == .repositories, !model.groups.isEmpty else { return nil }
        if !model.denied.isEmpty { return StepText.denied(model.denied) }
        if !model.unreadable.isEmpty {
            return L("Could not read: %@", StepText.list(model.groups.filter { !$0.isReadable }.map(\.repository.name)))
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
            return L("The current gh account cannot see: %@", StepText.list(hidden))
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
    var alternative: String?
    var alternativeAction: () -> Void = {}

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(.quiet).accessibilityHidden(true)
            Text(title).font(.headline)
            Text(detail).foregroundStyle(.quiet).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            if let button {
                Button(button, action: action).buttonStyle(.borderedProminent).controlSize(.large).padding(.top, 6)
            }
            if let alternative { Button(alternative, action: alternativeAction).buttonStyle(ReadableLink()) }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 36)
        .padding(.top, 12)
        .padding(.bottom, 28)
    }
}

struct LoadingRows: View {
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
