import Foundation
import WorkCore

@MainActor
enum StepText {
    static func sentence(_ item: WorkItem) -> String {
        switch item.nextStep {
        case .answerAgent(let kind, .permission): L("%@ asks for permission", kind.name)
        case .answerAgent(let kind, _): L("%@ is waiting for you", kind.name)
        case .agentWorking(let kind): L("%@ is working", kind.name)
        case .endAgent(let kind): L("Merged, but %@ is still open here", kind.name)
        case .resolveConflicts(let count): L(count, one: "1 file with conflicts", many: "%d files with conflicts")
        case .finishOperation(let operation): operationSentence(operation)
        case .fixChecks(let names): names.first.map { L("Checks failed: %@", $0) } ?? L("Checks failed")
        case .answerReview: L("Changes requested")
        case .updateBranch: L("Conflicts with the base branch")
        case .merge: L("Ready to merge")
        case .close: L("Merged, folder can be removed")
        case .switchBack: L("Merged, this folder is still on it")
        case .commit(let count): L(count, one: "1 change to commit", many: "%d changes to commit")
        case .push(let count): L(count, one: "1 commit to push", many: "%d commits to push")
        case .waitChecks: L("Checks running")
        case .waitReview: L("Waiting for review")
        case .finishDraft: L("Draft pull request")
        case .reopenOrDrop: L("Pull request closed without merging")
        case .openPullRequest: item.remote == nil ? L("Pull request not checked") : L("No pull request yet")
        case .pull(let count): L(count, one: "1 commit to pull", many: "%d commits to pull")
        case .start: L("Nothing committed yet")
        case .chooseBranch: L("Not on a branch")
        case .addRemote: L("Only on this Mac")
        case .nothing: item.isIntegrated ? L("Merged") : L("Nothing pending")
        }
    }

    static func facts(_ item: WorkItem) -> [String] {
        var facts: [String] = []
        let uncommitted = item.branch.worktree?.uncommitted ?? 0
        if uncommitted > 0, item.nextStep != .commit(uncommitted) {
            facts.append(L(uncommitted, one: "1 change to commit", many: "%d changes to commit"))
        }
        if item.unpushed > 0, item.hasRemote, item.nextStep != .push(item.unpushed) {
            facts.append(L(item.unpushed, one: "1 commit to push", many: "%d commits to push"))
        }
        if let agent = item.agents.first, !mentionsAgent(item.nextStep) { facts.append(presence(agent)) }
        if let number = item.pullRequest?.number { facts.append("#\(number)") }
        return facts
    }

    static func title(_ link: WorkItem.GitHubLink) -> String {
        switch link {
        case .pullRequest(let number, _): L("Pull Request #%@", String(number))
        case .newPullRequest: L("Create Pull Request")
        case .branch: L("GitHub")
        }
    }

    static func short(_ path: String) -> String { (path as NSString).abbreviatingWithTildeInPath }

    static func period(_ period: ActivityPeriod) -> String {
        period == .today ? L("Today") : period.days.map { L("Last %d Days", $0) } ?? L("Always")
    }

    static func others(_ groups: [RepositoryGroup]) -> String {
        let unsaved = groups.count(where: \.isUnsaved)
        if unsaved == 0 { return L("%d more", groups.count) }
        return L("%d more, %d not saved", groups.count, unsaved)
    }

    static func server(_ server: LocalServer, in item: WorkItem?, showing choices: Preferences) -> (title: String, line: String?) {
        let port = server.ports.first.map(String.init)
        let service = choices.showsServerService || port == nil ? server.name : nil
        let last = port.map { L("port %@", $0) }
        if choices.showsServerRepository, let item {
            return (item.repository.name, [title(item), service, last].compactMap { $0 }.joined(separator: "  ·  "))
        }
        if let service { return (service, last) }
        return (L("Port %@", port ?? ""), nil)
    }

    static func cost(_ dollars: Double) -> String {
        L("estimated cost US$ %@", dollars.formatted(.number.precision(.fractionLength(2)).locale(L10n.locale)))
    }

    static func attention(_ model: WorkModel) -> String {
        if model.attentionCount > 0 { return L(model.attentionCount, one: "1 item needs you", many: "%d items need you") }
        let unchecked = model.unchecked
        if unchecked.isEmpty { return L("Nothing needs you now") }
        return L("Not checked yet: %@", list(unchecked.map(source)))
    }

    private static func source(_ source: WorkModel.Source) -> String {
        switch source {
        case .repositories: L("repositories")
        case .agents: L("agents")
        case .gitHub: L("GitHub")
        }
    }

    static func list(_ parts: [String]) -> String {
        let formatter = ListFormatter()
        formatter.locale = L10n.locale
        return formatter.string(from: parts) ?? parts.joined(separator: ", ")
    }

    static func denied(_ folders: [String]) -> String {
        L("macOS did not allow access to: %@", list(folders.map(FileManager.default.displayName)))
    }

    static var estimateNote: String {
        L("An estimate from the usage saved on this Mac, at API list prices. It leaves out some of Claude Code's internal calls. It is not a bill: with a subscription you are not charged this amount.")
    }

    static func tokens(_ count: Int) -> String { count.formatted(.number.notation(.compactName).locale(L10n.locale)) }

    static func presence(_ agent: AgentPresence) -> String {
        switch agent.activity {
        case .working: L("%@ is working", agent.kind.name)
        case .waiting(.permission): L("%@ asks for permission", agent.kind.name)
        case .waiting: L("%@ is waiting for you", agent.kind.name)
        case .idle: L("%@ stopped", agent.kind.name)
        case .failed: L("%@ stopped with an error", agent.kind.name)
        case .open: L("%@ is open", agent.kind.name)
        }
    }

    private static func mentionsAgent(_ step: NextStep) -> Bool {
        switch step {
        case .answerAgent, .agentWorking, .endAgent: true
        default: false
        }
    }

    static func title(_ item: WorkItem) -> String { item.branch.name ?? String(item.branch.head.prefix(7)) }

    static func age(_ date: Date, now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return L("now") }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.locale = L10n.locale
        return formatter.localizedString(for: date, relativeTo: now)
    }

    static func usage(_ usage: ServerUsage) -> String {
        let memory = usage.memory.formatted(.byteCount(style: .memory).locale(L10n.locale))
        guard let cpu = usage.cpu else { return memory }
        return "\(L("CPU")) \((cpu / 100).formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))), \(memory)"
    }

    static func blocker(_ blocker: CloseBlocker) -> String {
        switch blocker {
        case .noWorktree: L("This branch has no folder of its own.")
        case .mainWorktree: L("This is the repository's main folder. It is never removed.")
        case .locked: L("The worktree is locked in Git.")
        case .detached: L("The folder is not on a branch, so its commits could be lost.")
        case .operationInProgress: L("A merge or rebase is not finished.")
        case .noRemote: L("The repository has no remote, so its commits exist only on this Mac.")
        case .notIntegrated: L("The branch is not merged yet.")
        case .uncommitted(let count): L(count, one: "1 change is not committed.", many: "%d changes are not committed.")
        case .untracked(let count): L(count, one: "1 file is not in Git.", many: "%d files are not in Git.")
        case .hiddenChanges(let count): L(count, one: "1 change is hidden from Git status.", many: "%d changes are hidden from Git status.")
        case .unpushed(let count): L(count, one: "1 commit is not pushed.", many: "%d commits are not pushed.")
        case .nestedRepository(let path): L("There is another repository inside: %@", path)
        case .unremovable(let path): L("This folder or file is protected and cannot be removed: %@", path)
        case .agentInUse(let kind): L("%@ is using this folder. End that session first.", kind.name)
        case .changedOnDisk: L("The folder could not be checked. Refresh and try again.")
        }
    }

    private static func operationSentence(_ operation: WorktreeState.Operation) -> String {
        switch operation {
        case .merge: L("Merge not finished")
        case .rebase: L("Rebase not finished")
        case .cherryPick: L("Cherry-pick not finished")
        case .revert: L("Revert not finished")
        case .bisect: L("Bisect not finished")
        }
    }
}
