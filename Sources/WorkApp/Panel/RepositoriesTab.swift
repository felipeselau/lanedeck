import SwiftUI
import WorkCore

struct RepositoriesTab: View {
    let model: WorkModel
    let actions: PanelActions
    let now: Date
    @FocusState private var focus: AnyHashable?

    var body: some View {
        if !model.groups.isEmpty {
            ScrollViewReader { reader in
                PanelList {
                    ForEach(model.groups) { group in
                        RepositoryHeader(group: group, model: model, focus: $focus).id(group.id)
                        if model.isOpen(group) {
                            ForEach(group.items) { item in
                                WorkRow(item: item, model: model, actions: actions, now: now, focus: $focus).id(item.id)
                            }
                        }
                    }
                    if offersPersonalFolders { PersonalFoldersOffer(model: model, include: actions.includePersonalFolders) }
                }
                .arrowKeys(over: stops, focus: $focus)
                .onKeyPress(.leftArrow) { setOpen(false) }
                .onKeyPress(.rightArrow) { setOpen(true) }
                .onChange(of: model.revealed, initial: true) { _, revealed in
                    guard let revealed else { return }
                    Task {
                        reader.scrollTo(revealed)
                        focus = revealed
                        model.finishReveal()
                    }
                }
            }
        } else if !model.hasLoaded {
            LoadingRows()
        } else {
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
    }

    private var stops: [AnyHashable] {
        model.groups.flatMap { group in [AnyHashable(group.id)] + (model.isOpen(group) ? group.items.map { AnyHashable($0.id) } : []) }
    }

    private func setOpen(_ isOpen: Bool) -> KeyPress.Result {
        guard let group = model.groups.first(where: { AnyHashable($0.id) == focus }), !group.items.isEmpty, model.isOpen(group) != isOpen
        else { return .ignored }
        model.toggle(group)
        return .handled
    }

    private var offersPersonalFolders: Bool {
        model.hasLoaded && !model.preferences.includesPersonalFolders && model.preferences.offersPersonalFolders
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
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .rotationEffect(.degrees(isOpen && !group.items.isEmpty ? 90 : 0))
                    .foregroundStyle(.tertiary)
                    .frame(width: 12)
                    .opacity(group.items.isEmpty ? 0 : 1)
                Text(group.repository.name).fontWeight(.semibold).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 8)
                if needsYou { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(.orange).font(.subheadline) }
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
        .accessibilityLabel([group.repository.name, detail, needsYou ? L("needs you") : ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityValue(isOpen ? L("Expanded") : L("Collapsed"))
        .accessibilityAddTraits(.isHeader)
    }

    private var needsYou: Bool { group.needsAttention && !isOpen }

    private var path: String {
        let store = group.repository.commonDirectory
        return store.hasSuffix("/.git") ? String(store.dropLast(5)) : store
    }

    private var detail: String {
        if !group.isReadable { return L("Could not be read") }
        if group.active.isEmpty { return L("Nothing in progress") }
        return isOpen ? "" : L(group.active.count, one: "1 branch in progress", many: "%d branches in progress")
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
