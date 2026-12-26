import SwiftUI
import WorkCore

struct RepositoriesTab: View {
    let model: WorkModel
    let actions: PanelActions
    let now: Date
    @FocusState private var focus: WorkItem.ID?

    var body: some View {
        if !model.groups.isEmpty {
            ScrollViewReader { reader in
                PanelList {
                    ForEach(model.groups) { group in
                        RepositoryHeader(group: group, model: model)
                        if model.isOpen(group) {
                            ForEach(group.items) { item in
                                WorkRow(item: item, model: model, actions: actions, now: now, focus: $focus).id(item.id)
                            }
                        }
                    }
                    if offersPersonalFolders { PersonalFoldersOffer(model: model, include: actions.includePersonalFolders) }
                }
                .arrowKeys(over: model.groups.filter(model.isOpen).flatMap(\.items).map(\.id), focus: $focus)
                .onChange(of: model.revealed, initial: true) { _, revealed in
                    guard let revealed else { return }
                    reader.scrollTo(revealed)
                    focus = revealed
                    model.finishReveal()
                }
            }
        } else if !model.hasLoaded {
            LoadingRows()
        } else {
            EmptyPage(
                symbol: "folder", title: L("No repository found"),
                detail: model.preferences.includesPersonalFolders
                    ? L("Your home folder was searched. Choose a folder if your code is somewhere else.")
                    : L("Your home folder was searched, except Desktop, Documents, Downloads and iCloud Drive, which need your permission."),
                button: model.preferences.includesPersonalFolders ? L("Choose Folder…") : L("Include These Folders"),
                action: model.preferences.includesPersonalFolders ? actions.chooseFolder : actions.includePersonalFolders,
                alternative: model.preferences.includesPersonalFolders ? nil : L("Choose Folder…"),
                alternativeAction: actions.chooseFolder
            )
        }
    }

    private var offersPersonalFolders: Bool {
        model.hasLoaded && !model.preferences.includesPersonalFolders && model.preferences.offersPersonalFolders
    }
}

private struct RepositoryHeader: View {
    let group: RepositoryGroup
    let model: WorkModel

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
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
        .help((path as NSString).abbreviatingWithTildeInPath)
        .contextMenu {
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
            Button(L("Hide This Repository")) { Task { await model.hide(group.repository) } }
        }
        .accessibilityLabel("\(group.repository.name), \(detail)")
        .accessibilityValue(isOpen ? L("Expanded") : L("Collapsed"))
        .accessibilityAddTraits(.isHeader)
    }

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
