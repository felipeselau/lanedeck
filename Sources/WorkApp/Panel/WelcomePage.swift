import SwiftUI

struct WelcomePage: View {
    let model: WorkModel
    let companions: Companions
    let actions: PanelActions

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(L("Welcome to {app}")).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
                Text(L("Each branch in progress gets one line, with its agent, server, changes and pull request. Nothing is stopped or removed without your confirmation."))
                    .foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
            WelcomeRow(symbol: "folder", title: repositories, detail: place) {
                if model.hasLoaded { Button(L("Add Folder…"), action: actions.chooseFolder) } else { ProgressView().controlSize(.small) }
            }
            WelcomeRow(symbol: "arrow.triangle.pull", title: L("GitHub"), detail: gitHub) { EmptyView() }
            WelcomeRow(symbol: "bell", title: L("Notifications"), detail: notices) {
                if companions.notifier.permission == .denied {
                    Button(L("Open System Settings"), action: companions.notifier.openSystemSettings)
                } else if model.preferences.alerts.isEmpty {
                    Button(L("Turn On")) {
                        model.preferences.alerts = Set(WorkAlert.Kind.allCases)
                        Task { await companions.notifier.request() }
                    }
                }
            }
            HStack(alignment: .center, spacing: 12) {
                Text(L("Once a day, {app} asks GitHub whether there is a new version. You can turn this off in Settings."))
                    .font(.caption)
                    .foregroundStyle(.quiet)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(L("Start"), action: actions.start).buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task { await companions.notifier.refresh() }
    }

    private var repositories: String {
        model.hasLoaded ? L(model.groups.count, one: "1 repository found", many: "%d repositories found") : L("Looking for repositories")
    }

    private var place: String {
        model.hasLoaded
            ? L("Your home folder was searched. Choose a folder if your code is somewhere else.")
            : L("Looking in your home folder. The first time can take a little longer.")
    }

    private var gitHub: String {
        switch model.access {
        case .ready: L("Signed in through gh, so pull requests and checks are shown.")
        case .signedOut: L("Run “gh auth login” in the terminal to see pull requests and checks.")
        case .notInstalled: L("Install GitHub's gh tool to see pull requests and checks.")
        case nil: L("Pull requests and checks come from GitHub's gh tool, with the account you use in it.")
        }
    }

    private var notices: String {
        if companions.notifier.permission == .denied, !model.preferences.alerts.isEmpty { return L("macOS is blocking notifications from {app}.") }
        return model.preferences.alerts.isEmpty
            ? L("Know when an agent waits for you or stops, and when checks fail. They are off.")
            : L("On. Choose which ones in Settings.")
    }
}

private struct WelcomeRow<Control: View>: View {
    let symbol: String
    let title: String
    let detail: String
    @ViewBuilder let control: Control

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 17)).frame(width: 22).foregroundStyle(.tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.quiet).fixedSize(horizontal: false, vertical: true)
                control.padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }
}
