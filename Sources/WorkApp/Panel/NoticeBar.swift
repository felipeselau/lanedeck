import SwiftUI
import WorkCore

struct NoticeBar: View {
    let notice: WorkModel.Notice
    let model: WorkModel

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isProblem ? .orange : .green)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(text).fixedSize(horizontal: false, vertical: true)
                if case .serverStillRunning(let server) = notice {
                    HStack {
                        Button(L("Leave It Running")) { model.notice = nil }
                        Button(L("Force to Stop"), role: .destructive) {
                            model.notice = nil
                            Task { await model.stop(server, force: true) }
                        }
                    }
                    .controlSize(.small)
                }
            }
            Spacer(minLength: 0)
            Button { model.notice = nil } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)) }
                .buttonStyle(.plain)
                .foregroundStyle(.quiet)
                .accessibilityLabel(L("Dismiss"))
        }
        .font(.subheadline)
        .padding(10)
        .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var isProblem: Bool {
        switch notice {
        case .closed, .serverStopped: false
        default: true
        }
    }

    private var text: String {
        switch notice {
        case .closed(let name): L("The folder of %@ was removed. The branch is still in the repository.", name)
        case .serverStopped(let name): L("%@ was stopped.", name)
        case .serverStillRunning(let server):
            L("%@ did not stop when asked. Forcing it can lose what it has not saved.", server.name)
        case .serverChanged: L("The server changed since it was shown, so nothing was stopped. Look at the list again.")
        case .serverNotAllowed: L("This process is not a server that can be stopped here.")
        case .agentNotFound(let name): L("%@ is no longer where it was, so nothing was opened. Look at the list again.", name)
        case .closeFailed(let reason): L("Git did not remove the folder: %@", reason)
        }
    }
}
