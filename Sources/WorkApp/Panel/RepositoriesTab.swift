import SwiftUI
import WorkCore

struct RepositoriesTab: View {
    let model: WorkModel
    let actions: PanelActions
    let now: Date
    @FocusState private var focus: AnyHashable?

    var body: some View {
        if !model.groups.isEmpty || model.attentionCount > 0 {
            ScrollViewReader { reader in
                PanelList {
                    if model.attentionCount > 0 { AttentionBlock(model: model, actions: actions, now: now, focus: $focus) }
                    if !model.groups.isEmpty { PeriodRow(model: model, focus: $focus) }
                    ForEach(model.shown) { section($0) }
                    if model.groups.isEmpty, model.hasLoaded { nothingFound }
                    if !model.groups.isEmpty, model.shown.isEmpty, model.hasLoaded { NothingInPeriod(period: model.period) }
                    if model.showsOthers, !model.others.isEmpty {
                        GroupTitle(text: L("Outside This Period"))
                        ForEach(model.others) { section($0) }
                    }
                    if !model.groups.isEmpty, offersPersonalFolders { PersonalFoldersOffer(model: model, include: actions.includePersonalFolders) }
                }
                .listKeys(over: stops, focus: $focus, actions: rowActions)
                .onKeyPress(.leftArrow) { setOpen(false) }
                .onKeyPress(.rightArrow) { setOpen(true) }
                .onReveal(model, reader: reader, focus: $focus)
            }
        } else if !model.hasLoaded {
            LoadingRows()
        } else {
            nothingFound
        }
    }

    @ViewBuilder
    private func section(_ group: RepositoryGroup) -> some View {
        RepositoryHeader(group: group, model: model, actions: RowActions(model: model, actions: actions).of(group), focus: $focus).id(group.id)
        if model.isOpen(group) {
            ForEach(group.current + group.quiet) { WorkRow(item: $0, model: model, actions: actions, now: now, focus: $focus) }
            if !group.inactive.isEmpty {
                InactiveHeader(group: group, model: model, focus: $focus)
                if model.showsInactive(group) {
                    ForEach(group.inactive) { WorkRow(item: $0, model: model, actions: actions, now: now, focus: $focus) }
                }
            }
        }
    }

    @ViewBuilder
    private var nothingFound: some View {
        if model.areAllHidden {
            EmptyPage(
                symbol: "eye.slash", title: L("All repositories are hidden"), detail: L("You hid every repository that was found. Show them again in Settings."),
                button: L("Open Settings"), action: actions.settings
            )
        } else {
            noneFound
        }
    }

    private var noneFound: some View {
        EmptyPage(
            symbol: "folder", title: L("No repository found"),
            detail: !model.denied.isEmpty ? StepText.denied(model.denied) : model.preferences.includesPersonalFolders
                ? L("Your home folder was searched. Choose a folder if your code is somewhere else.")
                : L("Your home folder was searched, except Desktop, Documents, Downloads and iCloud Drive, which need your permission."),
            button: model.preferences.includesPersonalFolders ? L("Choose Folder…") : L("Include These Folders"),
            action: model.preferences.includesPersonalFolders ? actions.chooseFolder : actions.includePersonalFolders,
            alternative: model.preferences.includesPersonalFolders ? nil : L("Choose Folder…"),
            alternativeAction: actions.chooseFolder
        )
    }

    private var stops: [AnyHashable] {
        let top = model.waiting.map { AnyHashable($0.id) } + model.looseWaiting.map { AnyHashable($0.rowID) } + model.blocked.map { AnyHashable($0.id) }
        let more = model.others.isEmpty ? [] : [AnyHashable(PeriodRow.id)]
        return top + more + visible.flatMap { group -> [AnyHashable] in
            var stops = [AnyHashable(group.id)]
            guard model.isOpen(group) else { return stops }
            stops += (group.current + group.quiet).map { AnyHashable($0.id) }
            if !group.inactive.isEmpty { stops.append(AnyHashable(WorkModel.inactiveID(group))) }
            if model.showsInactive(group) { stops += group.inactive.map { AnyHashable($0.id) } }
            return stops
        }
    }

    private func rowActions(_ id: AnyHashable) -> [RowAction] {
        let rows = RowActions(model: model, actions: actions)
        if let item = model.items.first(where: { AnyHashable($0.id) == id }) { return rows.of(item) }
        if let agent = model.agentRows.first(where: { AnyHashable($0.value.rowID) == id }) { return rows.of(agent) }
        return model.groups.first { AnyHashable($0.id) == id }.map(rows.of) ?? []
    }

    private var visible: [RepositoryGroup] { model.shown + (model.showsOthers ? model.others : []) }

    private func setOpen(_ isOpen: Bool) -> KeyPress.Result {
        if focus == AnyHashable(PeriodRow.id), model.showsOthers != isOpen {
            model.toggleOthers()
            return .handled
        }
        for group in visible {
            if focus == AnyHashable(group.id), group.hasRows, model.isOpen(group) != isOpen {
                model.toggle(group)
                return .handled
            }
            if focus == AnyHashable(WorkModel.inactiveID(group)), model.showsInactive(group) != isOpen {
                model.toggleInactive(group)
                return .handled
            }
        }
        return .ignored
    }

    private var offersPersonalFolders: Bool {
        model.hasLoaded && !model.preferences.includesPersonalFolders && model.preferences.offersPersonalFolders
    }
}

private struct AttentionBlock: View {
    let model: WorkModel
    let actions: PanelActions
    let now: Date
    let focus: FocusState<AnyHashable?>.Binding

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text(L("Needs You")).fontWeight(.semibold).accessibilityAddTraits(.isHeader)
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
            .padding(.bottom, 4)
            ForEach(model.waiting) { WorkRow(item: $0, model: model, actions: actions, now: now, needsYou: true, focus: focus) }
            ForEach(model.looseWaiting, id: \.rowID) { agent in
                PanelRow(
                    title: (agent.workingDirectory as NSString).lastPathComponent, line: StepText.presence(agent), isExpanded: false,
                    focus: focus, id: agent.rowID, actions: RowActions(model: model, actions: actions).of(.init(value: agent)),
                    toggle: { model.reveal(agent) }
                ) {
                    if case .app = agent.host {
                        AgentPlace(agent: agent, model: model)
                    } else {
                        Button(L("See")) { model.reveal(agent) }.controlSize(.small).accessibilityHidden(true)
                    }
                } detail: {
                    EmptyView()
                }
            }
            ForEach(model.blocked) { WorkRow(item: $0, model: model, actions: actions, now: now, needsYou: true, focus: focus) }
        }
        .padding(.bottom, 4)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
    }
}

private struct PeriodRow: View {
    static let id = "outside the period"
    let model: WorkModel
    let focus: FocusState<AnyHashable?>.Binding

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 8) {
            Menu {
                Picker(L("Activity"), selection: $model.period) {
                    ForEach(ActivityPeriod.allCases, id: \.self) { Text(StepText.period($0)).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Text("\(StepText.period(model.period)) \(Image(systemName: "chevron.down"))").font(.subheadline)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
            .foregroundStyle(.quiet)
            .help(L("Show repositories with activity in this period"))
            .accessibilityLabel(L("Activity"))
            .accessibilityValue(StepText.period(model.period))
            Spacer(minLength: 0)
            if !model.others.isEmpty {
                Button(action: model.toggleOthers) {
                    HStack(spacing: 4) {
                        Text(StepText.others(model.others)).font(.subheadline).foregroundStyle(.quiet).lineLimit(1)
                        Chevron(isOpen: model.showsOthers)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusable(false)
                .rowFocus(focus, id: Self.id, activate: model.toggleOthers)
                .help(L("Repositories with no activity in this period. Not saved means changes without a commit or push."))
                .accessibilityLabel(StepText.others(model.others))
                .accessibilityValue(model.showsOthers ? L("Expanded") : L("Collapsed"))
            }
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
    }
}

private struct NothingInPeriod: View {
    let period: ActivityPeriod

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(L("Nothing in this period")).fontWeight(.medium)
            Text(L("No repository had activity in the period “%@”.", StepText.period(period)))
                .font(.subheadline)
                .foregroundStyle(.quiet)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .accessibilityElement(children: .combine)
    }
}

private struct InactiveHeader: View {
    let group: RepositoryGroup
    let model: WorkModel
    let focus: FocusState<AnyHashable?>.Binding

    private var text: String {
        L(group.inactive.count, one: "1 branch with no activity for over 2 weeks", many: "%d branches with no activity for over 2 weeks")
    }

    var body: some View {
        Button { model.toggleInactive(group) } label: {
            HStack(spacing: 6) {
                Text(text).font(.subheadline).foregroundStyle(.quiet).lineLimit(1)
                Chevron(isOpen: model.showsInactive(group))
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .rowFocus(focus, id: WorkModel.inactiveID(group)) { model.toggleInactive(group) }
        .accessibilityLabel(text)
        .accessibilityValue(model.showsInactive(group) ? L("Expanded") : L("Collapsed"))
    }
}

private struct Chevron: View {
    let isOpen: Bool

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 9, weight: .bold))
            .rotationEffect(.degrees(isOpen ? 90 : 0))
            .foregroundStyle(.quiet)
            .frame(width: 12)
            .accessibilityHidden(true)
    }
}

private struct RepositoryHeader: View {
    let group: RepositoryGroup
    let model: WorkModel
    let actions: [RowAction]
    let focus: FocusState<AnyHashable?>.Binding

    private var isOpen: Bool { model.isOpen(group) }

    var body: some View {
        Button { model.toggle(group) } label: {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.repository.name).font(.subheadline.weight(.semibold)).foregroundStyle(.quiet)
                        .lineLimit(1).truncationMode(.middle)
                    if group.hasRows { Chevron(isOpen: isOpen) }
                    Spacer(minLength: 8)
                    Text(detail).font(.subheadline).foregroundStyle(.quiet).lineLimit(1)
                }
                if let shownPath { Text(shownPath).font(.caption).foregroundStyle(.quiet).lineLimit(1).truncationMode(.middle) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .rowFocus(focus, id: group.id) { model.toggle(group) }
        .padding(.top, 4)
        .help((path as NSString).abbreviatingWithTildeInPath)
        .rowActions(actions)
        .spokenActions(actions)
        .accessibilityLabel([group.repository.name, detail, shownPath ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(isOpen ? L("Expanded") : L("Collapsed"))
        .accessibilityAddTraits(.isHeader)
    }

    private var shownPath: String? { model.preferences.showsRepositoryPath ? StepText.short(path) : nil }

    private var path: String { group.repository.folder }

    private var detail: String {
        if !group.isReadable { return L("Could not be read") }
        if isOpen, group.hasRows { return "" }
        if group.isUnsaved, !model.fitting.contains(group.id) { return L("Not saved") }
        if group.current.isEmpty { return group.attention.isEmpty ? L("Nothing in progress") : L("Shown above") }
        return L(group.current.count, one: "1 branch in progress", many: "%d branches in progress")
    }
}

private struct PersonalFoldersOffer: View {
    let model: WorkModel
    let include: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Desktop, Documents, Downloads and iCloud Drive were not searched. macOS will ask for permission."))
                    .foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("Include These Folders"), action: include).buttonStyle(ReadableLink())
            }
            Spacer(minLength: 0)
            Button { model.preferences.offersPersonalFolders = false } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
                .foregroundStyle(.quiet)
                .accessibilityLabel(L("Dismiss"))
        }
        .font(.subheadline)
        .padding(10)
        .padding(.top, 8)
    }
}
