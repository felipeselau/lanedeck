import SwiftUI

struct NotificationSettings: View {
    let preferences: Preferences
    let notifier: Notifier

    var body: some View {
        Section {
            ForEach(WorkAlert.Kind.allCases, id: \.self) { kind in
                Toggle(title(kind), isOn: Binding { preferences.alerts.contains(kind) } set: { isOn in
                    guard isOn else {
                        preferences.alerts.remove(kind)
                        return
                    }
                    preferences.alerts.insert(kind)
                    Task { await notifier.request() }
                })
            }
            if notifier.permission == .denied, !preferences.alerts.isEmpty {
                LabeledContent(L("macOS is blocking notifications from {app}.")) {
                    Button(L("Open System Settings"), action: notifier.openSystemSettings)
                }
            }
        } header: {
            Text(L("Notifications"))
        } footer: {
            Text(L("They show the branch and the repository, never the conversation. Agents are checked every minute and GitHub every ten. In Low Power Mode, only while the panel is open."))
                .foregroundStyle(.quiet)
        }
        .task { await notifier.refresh() }
    }

    private func title(_ kind: WorkAlert.Kind) -> String {
        switch kind {
        case .waiting: L("When an agent waits for you")
        case .stopped: L("When an agent stops")
        case .checks: L("When checks fail on GitHub")
        }
    }
}

struct UpdateSettings: View {
    @Bindable var preferences: Preferences
    let updates: AppUpdate

    var body: some View {
        Section {
            LabeledContent(L("Version"), value: AppIdentity.version)
            if let version = updates.newer, let page = updates.page {
                LabeledContent(L("Version %@ is available", version.text)) {
                    Button(L("See on GitHub")) { NSWorkspace.shared.open(page) }
                }
            }
            Toggle(L("Check for new versions"), isOn: $preferences.checksForUpdates)
        } footer: {
            Text(L("Once a day, {app} asks GitHub for its latest version. It sends nothing about you or your repositories, and it installs nothing."))
                .foregroundStyle(.quiet)
        }
        .onChange(of: preferences.checksForUpdates) { Task { await updates.check() } }
    }
}

struct HelpSettings: View {
    let introduce: () -> Void

    var body: some View {
        Section {
            Button(L("Show the Introduction"), action: introduce)
            if let page = Feedback.page() { Button(L("Send Feedback…")) { NSWorkspace.shared.open(page) } }
        } footer: {
            Text(L("Feedback opens a new issue on GitHub in your browser, with the versions of {app} and macOS filled in. Issues are public, and nothing is sent until you submit it."))
                .foregroundStyle(.quiet)
        }
    }
}
