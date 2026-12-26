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
                    ForEach(model.groups) { group in
                        RepositoryHeader(group: group, model: model, focus: $focus).id(group.id)
                        if model.isOpen(group) {
                            ForEach(group.current + group.quiet) { item in
                                WorkRow(item: item, model: model, actions: actions, now: now, focus: $focus)
                            }
                            if !group.inactive.isEmpty {
                                InactiveHeader(group: group, model: model, focus: $focus)
                                if model.showsInactive(group) {
                                    ForEach(group.inactive) { item in
                                        WorkRow(item: item, model: model, actions: actions, now: now, focus: $focus)
                                    }
                                }
                            }
                        }
                    }
                    if model.groups.isEmpty, model.hasLoaded { nothingFound }
                    if !model.groups.isEmpty, offersPersonalFolders { PersonalFoldersOffer(model: model, include: actions.includePersonalFolders) }
                }
                .arrowKeys(over: stops, focus: $focus)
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

    private var nothingFound: some View {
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
        let top = model.attention.map { AnyHashable($0.id) } + model.looseWaiting.map { AnyHashable($0.rowID) }
        return top + model.groups.flatMap { group -> [AnyHashable] in
            var stops = [AnyHashable(group.id)]
            guard model.isOpen(group) else { return stops }
            stops += (group.current + group.quiet).map { AnyHashable($0.id) }
            if !group.inactive.isEmpty { stops.append(AnyHashable(WorkModel.inactiveID(group))) }
            if model.showsInactive(group) { stops += group.inactive.map { AnyHashable($0.id) } }
            return stops
        }
    }

    private func setOpen(_ isOpen: Bool) -> KeyPress.Result {
        for group in model.groups {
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
            ForEach(model.attention) { WorkRow(item: $0, model: model, actions: actions, now: now, needsYou: true, focus: focus) }
            ForEach(model.looseWaiting, id: \.rowID) { agent in
                PanelRow(
                    title: (agent.workingDirectory as NSString).lastPathComponent, line: StepText.presence(agent), isExpanded: false,
                    focus: focus, id: agent.rowID, toggle: { model.reveal(agent) }
                ) {
                    Button(L("See")) { model.reveal(agent) }.controlSize(.small).accessibilityHidden(true)
                } detail: {
                    EmptyView()
                }
            }
        }
        .padding(.bottom, 4)
        .background(.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 4)
        .padding(.bottom, 6)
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
                Text(text).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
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
            .foregroundStyle(.tertiary)
            .frame(width: 12)
            .accessibilityHidden(true)
    }
}

private struct RepositoryHeader: View {
    let group: RepositoryGroup
    let model: WorkModel
    let focus: FocusState<AnyHashable?>.Binding

    private var isOpen: Bool { model.isOpen(group) }

    var body: some View {
        Button { model.toggle(group) } label: {
            HStack(spacing: 6) {
                Text(group.repository.name).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                if group.hasRows { Chevron(isOpen: isOpen) }
                Spacer(minLength: 8)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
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
        .contextMenu {
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            Button(L("Hide This Repository")) { Task { await model.hide(group.repository) } }
        }
        .accessibilityLabel([group.repository.name, detail].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(isOpen ? L("Expanded") : L("Collapsed"))
        .accessibilityAddTraits(.isHeader)
    }

    private var path: String {
        let store = group.repository.commonDirectory
        return store.hasSuffix("/.git") ? String(store.dropLast(5)) : store
    }

    private var detail: String {
        if !group.isReadable { return L("Could not be read") }
        if isOpen, group.hasRows { return "" }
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
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(L("Include These Folders"), action: include).buttonStyle(.link)
            }
            Spacer(minLength: 0)
            Button { model.preferences.offersPersonalFolders = false } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel(L("Dismiss"))
        }
        .font(.subheadline)
        .padding(10)
        .padding(.top, 8)
    }
}
