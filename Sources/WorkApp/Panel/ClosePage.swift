import SwiftUI
import WorkCore

struct ReviewingPage: View {
    let item: WorkItem
    let cancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(L("Checking %@…", StepText.title(item))).lineLimit(1).truncationMode(.middle)
            Spacer()
            Button(L("Cancel"), action: cancel).keyboardShortcut(.cancelAction)
        }
        .padding(16)
    }
}

struct ClosePage: View {
    let request: WorkModel.CloseRequest
    let model: WorkModel

    private var isAllowed: Bool { request.review.isAllowed }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isAllowed ? L("Remove the folder of %@?", StepText.title(request.item)) : L("The folder of %@ cannot be removed yet", StepText.title(request.item)))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if request.wasUpdated {
                    Label(L("Something changed since the last check. Look again."), systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.primary, .orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if isAllowed { consequences } else { blockers }
            HStack {
                Spacer()
                Button(isAllowed ? L("Cancel") : L("Back"), action: model.cancelClose).keyboardShortcut(.cancelAction)
                if isAllowed {
                    Button(role: .destructive) { Task { await model.confirmClose() } } label: {
                        Text(request.item.servers.isEmpty ? L("Remove Folder") : L("Stop Server and Remove Folder"))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .controlSize(.large)
            .disabled(request.isWorking)
            .overlay(alignment: .leading) { if request.isWorking { ProgressView().controlSize(.small) } }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var blockers: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(request.review.blockers, id: \.self) { blocker in
                Label(StepText.blocker(blocker), systemImage: "minus.circle").fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var consequences: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(request.item.servers) { server in
                Fact(symbol: "stop.circle", title: L("Stops %@", server.name), detail: server.ports.map { "localhost:\($0)" }.joined(separator: ", "))
            }
            Fact(symbol: "folder.badge.minus", title: L("Removes the folder"), detail: (request.review.path as NSString).abbreviatingWithTildeInPath)
            Fact(symbol: "checkmark.shield", title: L("The main project does not change"), detail: StepText.short(request.item.repository.folder))
            if !request.review.ignored.isEmpty { ignored }
            if !request.tools.isEmpty {
                Fact(symbol: "exclamationmark.triangle", title: L("Still open in this folder"), detail: names(request.tools))
            }
            if !request.agentsAbove.isEmpty {
                Fact(symbol: "exclamationmark.triangle", title: L("An agent is open in a folder above"), detail: L("It may be working here: %@", agentsAbove))
            }
            Fact(symbol: "arrow.triangle.branch", title: L("Keeps the branch and its commits"), detail: L("They stay in the repository."))
        }
    }

    private var ignored: some View {
        VStack(alignment: .leading, spacing: 6) {
            Fact(
                symbol: "eye.slash", title: L("Deletes files that Git ignores"),
                detail: L("They have no copy in Git and do not go to the Trash.")
            )
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(request.review.ignoredFilesFirst, id: \.self) { entry in
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.path).lineLimit(1).truncationMode(.middle).help(entry.path)
                            Spacer()
                            if let bytes = entry.bytes {
                                Text(bytes.formatted(.byteCount(style: .file).locale(L10n.locale))).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(10)
            }
            .font(.subheadline)
            .frame(height: min(CGFloat(request.review.ignored.count) * 19 + 18, 150))
            .background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.leading, 26)
        }
    }

    private var agentsAbove: String {
        request.agentsAbove.map { "\($0.kind.name), \(($0.workingDirectory as NSString).abbreviatingWithTildeInPath)" }.joined(separator: "; ")
    }

    private func names(_ tools: [LocalServer]) -> String { Set(tools.map(\.name)).sorted().joined(separator: ", ") }
}

private struct Fact: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 18).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
