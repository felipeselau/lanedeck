import Foundation

public enum NextStep: Equatable, Sendable {
    case answerAgent(AgentKind, AgentActivity.Reason)
    case agentWorking(AgentKind)
    case endAgent(AgentKind)
    case resolveConflicts(Int)
    case finishOperation(WorktreeState.Operation)
    case fixChecks([String])
    case answerReview
    case updateBranch
    case merge
    case close
    case switchBack
    case commit(Int)
    case push(Int)
    case waitChecks
    case waitReview
    case finishDraft
    case reopenOrDrop
    case openPullRequest
    case pull(Int)
    case start
    case chooseBranch
    case addRemote
    case nothing
}

public enum WorkSection: Int, CaseIterable, Comparable, Sendable {
    case attention
    case progress
    case closable

    public static func < (left: Self, right: Self) -> Bool { left.rawValue < right.rawValue }
}

extension NextStep {
    var isLocalWork: Bool {
        switch self {
        case .commit, .push, .openPullRequest, .start, .chooseBranch, .addRemote, .nothing, .switchBack: true
        default: false
        }
    }

    public var isAgentWaiting: Bool { if case .answerAgent = self { true } else { false } }
}

extension WorkItem {
    public var pullRequest: PullRequest? {
        guard let found = remote?.pullRequest else { return nil }
        return found.state == .open || found.head == branch.head ? found : nil
    }

    public var hasMergeProof: Bool {
        guard let found = remote?.pullRequest, found.state == .merged, let defaultBranch, branch.name != nil else { return false }
        return !branch.head.isEmpty && found.head == branch.head && found.base == defaultBranch
    }

    public var isIntegrated: Bool { !branch.isDefault && (branch.integration == .integrated || hasMergeProof) }

    public var isReadyToClean: Bool {
        guard isIntegrated, hasRemote, branch.name != nil else { return false }
        return branch.worktree == nil ? unpushed == 0 : nextStep == .close
    }

    public var unpushed: Int { hasMergeProof ? 0 : branch.unpushed }

    public var agentUsage: SessionUsage? {
        let known = agents.compactMap(\.usage)
        return known.count == agents.filter { $0.session != nil }.count ? SessionUsage.total(known) : nil
    }

    public var lastActivity: Date {
        let moved = [branch.lastMove, branch.worktree?.lastMove].compactMap { $0 }.max() ?? branch.lastCommit
        return max(moved, branch.worktree?.lastEdit ?? .distantPast)
    }

    public var isUnsaved: Bool { (branch.worktree?.uncommitted ?? 0) > 0 || unpushed > 0 }

    public func isInactive(at now: Date) -> Bool {
        section != .attention && agents.isEmpty && servers.isEmpty && !isUnsaved
            && now.timeIntervalSince(lastActivity) > 14 * 24 * 60 * 60
    }

    public var nextStep: NextStep {
        for agent in agents { if case .waiting(let reason) = agent.activity { return .answerAgent(agent.kind, reason) } }
        let step = branchStep
        if step == .close, let agent = agents.first { return agent.activity == .working ? .agentWorking(agent.kind) : .endAgent(agent.kind) }
        if let agent = agents.first(where: { $0.activity == .working }), step.isLocalWork { return .agentWorking(agent.kind) }
        return step
    }

    private var branchStep: NextStep {
        let folder = branch.worktree
        if let folder, folder.conflicted > 0 { return .resolveConflicts(folder.conflicted) }
        if let operation = folder?.operation { return .finishOperation(operation) }
        let uncommitted = folder?.uncommitted ?? 0
        let isClean = uncommitted == 0 && unpushed == 0

        if isIntegrated, isClean {
            if folder?.isMain == true { return .switchBack }
            return folder == nil || folder?.isLocked == true || !hasRemote ? .nothing : .close
        }
        let open = pullRequest.flatMap { $0.state == .open ? $0 : nil }
        if !isIntegrated, case .failed(let names) = remote?.checks { return .fixChecks(names) }
        if let open {
            if open.review == .changesRequested { return .answerReview }
            if open.hasConflicts { return .updateBranch }
        }
        if uncommitted > 0 { return .commit(uncommitted) }
        if branch.name == nil { return .chooseBranch }
        if !hasRemote { return branch.isDefault ? .nothing : .addRemote }
        if unpushed > 0 { return .push(unpushed) }
        if branch.behind > 0 { return .pull(branch.behind) }
        if remote?.checks == .running { return .waitChecks }
        if let open {
            if open.isDraft { return .finishDraft }
            return open.review == .required ? .waitReview : .merge
        }
        if branch.isDefault { return .nothing }
        if pullRequest?.state == .closed { return .reopenOrDrop }
        if branch.integration == .unstarted { return .start }
        return .openPullRequest
    }

    public var section: WorkSection {
        switch nextStep {
        case .answerAgent, .resolveConflicts, .finishOperation, .fixChecks, .answerReview, .updateBranch: .attention
        case .close: .closable
        default: .progress
        }
    }
}
