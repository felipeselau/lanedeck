import SwiftUI
import WorkCore
import WorkSystem

struct SettingsView: View {
    static let size = CGSize(width: 480, height: 640)
    let model: WorkModel
    let login: LoginItem
    let companions: Companions
    let addFolder: () -> Void
    var introduce: () -> Void = {}
    var height = Self.size.height

    var body: some View {
        @Bindable var model = model
        @Bindable var preferences = model.preferences
        Form {
            Section {
                Picker(L("Repositories with activity"), selection: $model.period) {
                    ForEach(ActivityPeriod.allCases, id: \.self) { Text(StepText.period($0)).tag($0) }
                }
                Toggle(L("Repository folder path"), isOn: $preferences.showsRepositoryPath)
                Toggle(L("Server repository and branch"), isOn: $preferences.showsServerRepository)
                Toggle(L("Server service, such as next or vite"), isOn: $preferences.showsServerService)
                Toggle(L("Server folder path"), isOn: $preferences.showsServerPath)
                Toggle(L("Estimated agent cost"), isOn: $preferences.showsAgentCost)
                Toggle(L("Agent tokens"), isOn: $preferences.showsAgentTokens)
            } header: {
                Text(L("What to Show"))
            } footer: {
                Text(L("Repositories outside the period are folded at the end of the list, with a count of those with changes not committed or pushed. A repository that needs you, or has an open agent or server, is never folded. What you turn off stays in the details."))
                    .foregroundStyle(.quiet)
            }
            Section {
                Toggle(L("Look in Desktop, Documents, Downloads and iCloud Drive"), isOn: Binding { preferences.includesPersonalFolders } set: { isOn in
                    Task { await model.includePersonalFolders(isOn) }
                })
                if !model.denied.isEmpty {
                    LabeledContent(StepText.denied(model.denied)) {
                        Button(L("Open System Settings")) {
                            URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders").map { _ = NSWorkspace.shared.open($0) }
                        }
                    }
                }
                ForEach(preferences.roots, id: \.self) { root in
                    HStack {
                        Label((root.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder").lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Button(L("Remove")) {
                            preferences.removeRoot(root)
                            Task { await model.rootsChanged() }
                        }
                        .accessibilityLabel(L("Remove %@ from the list", root.lastPathComponent))
                    }
                }
                Button(L("Add Folder…"), action: addFolder)
            } header: {
                Text(L("Repositories"))
            } footer: {
                Text(L("Your home folder is always searched. macOS asks for permission for the folders above. Removing a folder from the list deletes nothing."))
                    .foregroundStyle(.quiet)
            }
            if !preferences.hidden.isEmpty {
                Section(L("Hidden Repositories")) {
                    ForEach(preferences.hidden, id: \.self) { store in
                        LabeledContent((folder(store) as NSString).abbreviatingWithTildeInPath) {
                            Button(L("Show")) {
                                preferences.unhide(store)
                                Task { await model.refresh(everything: true) }
                            }
                        }
                    }
                }
            }
            Section(L("Open In")) {
                AppPicker(title: L("Editor"), identifiers: OpenIn.editors, choice: $preferences.editor)
                AppPicker(title: L("Terminal"), identifiers: OpenIn.terminals, choice: $preferences.terminal)
            }
            NotificationSettings(preferences: preferences, notifier: companions.notifier)
            Section {
                LabeledContent(L("GitHub")) { Text(gitHub).foregroundStyle(.quiet) }
            } footer: {
                Text(L("Uses the account you signed in to with gh. {app} never sees or stores your token.")).foregroundStyle(.quiet)
            }
            Section {
                Toggle(L("Open at login"), isOn: Binding { login.isOn } set: { login.set($0) })
                if login.needsApproval { Text(L("Allow it in System Settings, under Login Items.")).foregroundStyle(.quiet) }
                if let problem = login.problem { Text(problem).foregroundStyle(.quiet) }
            }
            UpdateSettings(preferences: preferences, updates: companions.updates)
            HelpSettings(introduce: introduce)
        }
        .formStyle(.grouped)
        .frame(width: Self.size.width, height: height)
        .onAppear { login.refresh() }
    }

    private func folder(_ store: String) -> String { store.hasSuffix("/.git") ? String(store.dropLast(5)) : store }

    private var gitHub: String {
        switch model.access {
        case .ready: L("Signed in")
        case .signedOut: L("Not signed in")
        case .notInstalled: L("gh is not installed")
        case nil: L("Not checked yet")
        }
    }
}

private struct AppPicker: View {
    let title: String
    let identifiers: [String]
    @Binding var choice: String?

    var body: some View {
        let installed = OpenIn.installed(identifiers)
        if installed.isEmpty {
            LabeledContent(title, value: L("None found, Finder is used"))
        } else {
            Picker(title, selection: Binding { OpenIn.chosen(choice, from: identifiers) ?? "" } set: { choice = $0 }) {
                ForEach(installed, id: \.self) { Text(OpenIn.name($0)).tag($0) }
            }
        }
    }
}
