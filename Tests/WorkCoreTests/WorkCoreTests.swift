import Foundation
import Testing
@testable import WorkCore

private let slug = GitHubSlug(owner: "acme", name: "shop")
private let repository = Repository(commonDirectory: "/code/shop/.git", name: "shop")

private func date(_ day: Double) -> Date { Date(timeIntervalSince1970: day * 86_400) }

private func folder(_ path: String = "/code/shop-login", main: Bool = false) -> WorktreeState {
    WorktreeState(path: path, isMain: main)
}

private func branch(_ name: String? = "login", _ change: (inout BranchState) -> Void = { _ in }) -> BranchState {
    var state = BranchState(name: name, head: "aaa", lastCommit: date(1), worktree: folder())
    change(&state)
    return state
}

private func pull(_ change: (inout PullRequest) -> Void = { _ in }) -> PullRequest {
    var found = PullRequest(number: 7, title: "Login", url: slug.url, head: "aaa", base: "main")
    change(&found)
    return found
}

private func item(_ state: BranchState, _ request: PullRequest? = nil, checks: CheckState = .none, hasRemote: Bool = true) -> WorkItem {
    WorkItem(
        repository: repository, github: slug, hasRemote: hasRemote, branch: state,
        remote: RemoteBranch(pullRequest: request, checks: checks, checkedCommit: "aaa")
    )
}

private func server(_ directory: String, port: Int = 3000) -> LocalServer {
    LocalServer(
        identity: ProcessIdentity(pid: 9, startSeconds: 1, startMicroseconds: 1, command: "node dev"), name: "node",
        ports: [port], workingDirectory: directory, usage: ServerUsage(cpu: nil, memory: 1)
    )
}

@Suite struct NextStepTests {
    @Test func conflictsComeBeforeEverything() {
        let state = branch { $0.worktree?.conflicted = 2; $0.worktree?.operation = .merge }
        #expect(item(state, pull(), checks: .failed(["test"])).nextStep == .resolveConflicts(2))
    }

    @Test func failedChecksComeBeforeUncommittedChanges() {
        let state = branch { $0.worktree?.changed = 3 }
        let found = item(state, pull(), checks: .failed(["test"]))
        #expect(found.nextStep == .fixChecks(["test"]))
        #expect(found.section == .attention)
    }

    @Test func requestedChangesAndMergeConflictsNeedThePerson() {
        #expect(item(branch(), pull { $0.review = .changesRequested }).nextStep == .answerReview)
        #expect(item(branch(), pull { $0.hasConflicts = true }).nextStep == .updateBranch)
    }

    @Test func localWorkComesInOrder() {
        #expect(item(branch { $0.worktree?.untracked = 1; $0.unpushed = 2 }).nextStep == .commit(1))
        #expect(item(branch { $0.unpushed = 2 }).nextStep == .push(2))
        #expect(item(branch()).nextStep == .openPullRequest)
        #expect(item(branch { $0.integration = .unstarted }).nextStep == .start)
    }

    @Test func openPullRequestSaysWhoItWaitsFor() {
        #expect(item(branch(), pull(), checks: .running).nextStep == .waitChecks)
        #expect(item(branch(), pull { $0.review = .required }, checks: .passed).nextStep == .waitReview)
        #expect(item(branch(), pull { $0.isDraft = true }, checks: .passed).nextStep == .finishDraft)
        #expect(item(branch(), pull { $0.review = .approved }, checks: .passed).nextStep == .merge)
    }

    @Test func mergeIsNotOfferedWhileWorkIsOnlyLocal() {
        #expect(item(branch { $0.unpushed = 1 }, pull { $0.review = .approved }, checks: .passed).nextStep == .push(1))
    }

    @Test func squashMergeOfThisCommitCanBeClosed() {
        let found = item(branch { $0.unpushed = 4 }, pull { $0.state = .merged })
        #expect(found.nextStep == .close)
        #expect(found.section == .closable)
    }

    @Test func mergedPullRequestOfAnotherCommitProvesNothing() {
        let found = item(branch { $0.unpushed = 1 }, pull { $0.state = .merged; $0.head = "old" })
        #expect(!found.isIntegrated)
        #expect(found.nextStep == .push(1))
        #expect(item(branch(), pull { $0.state = .merged; $0.head = "old" }).nextStep == .openPullRequest)
    }

    @Test func mergeIntoAnotherBranchIsNotIntegration() {
        #expect(!item(branch(), pull { $0.state = .merged; $0.base = "develop" }).isIntegrated)
    }

    @Test func closingIsNeverSuggestedForWorkThatWouldBeLost() {
        let dirty = branch { $0.integration = .integrated; $0.worktree?.changed = 1 }
        #expect(item(dirty).nextStep == .commit(1))
        let locked = branch { $0.integration = .integrated; $0.worktree?.isLocked = true }
        #expect(item(locked).nextStep == .nothing)
        let main = branch { $0.integration = .integrated; $0.worktree?.isMain = true }
        #expect(item(main).nextStep == .switchBack)
        #expect(item(branch { $0.unpushed = 1; $0.integration = .integrated }).nextStep == .push(1))
    }

    @Test func oldFailedChecksDoNotHideAnIntegratedBranch() {
        #expect(item(branch(), pull { $0.state = .merged }, checks: .failed(["lint"])).nextStep == .close)
    }

    @Test func folderWithoutBranchAsksForOne() {
        #expect(item(branch(nil)).nextStep == .chooseBranch)
    }

    @Test func repositoryWithoutRemoteNeverAsksToPush() {
        #expect(item(branch(), hasRemote: false).nextStep == .addRemote)
    }
}

@Suite struct WorkListTests {
    private func state(_ branches: [BranchState]) -> RepositoryState {
        RepositoryState(repository: repository, defaultBranch: "main", hasRemote: true, github: slug, branches: branches)
    }

    @Test func attentionComesFirstAndClosableLast() {
        let states = [state([
            branch("done") { $0.integration = .integrated; $0.lastCommit = date(9); $0.worktree = folder("/a") },
            branch("old") { $0.lastCommit = date(1); $0.worktree = folder("/b") },
            branch("recent") { $0.lastCommit = date(2); $0.worktree = folder("/c") },
            branch("broken") { $0.lastCommit = date(0); $0.worktree = folder("/d") },
        ])]
        let items = WorkList.items(states, remote: [slug: ["broken": RemoteBranch(checks: .failed(["test"]))]], servers: [])
        #expect(items.map(\.branch.name) == ["broken", "recent", "old", "done"])
    }

    @Test func editingAFileMovesABranchUp() {
        let states = [state([
            branch("a") { $0.lastCommit = date(5); $0.worktree = folder("/a") },
            branch("b") { $0.lastCommit = date(1); $0.worktree = folder("/b"); $0.worktree?.lastEdit = date(6) },
        ])]
        #expect(WorkList.items(states, remote: [:], servers: []).map(\.branch.name) == ["b", "a"])
    }

    @Test func serverBelongsToTheDeepestWorktree() {
        let states = [state([
            branch("main") { $0.isDefault = true; $0.worktree = folder("/code/shop", main: true) },
            branch("login") { $0.worktree = folder("/code/shop/.worktrees/login") },
        ])]
        let items = WorkList.items(states, remote: [:], servers: [server("/code/shop/.worktrees/login/web")])
        #expect(items.map(\.branch.name) == ["login"])
        #expect(items.first?.servers.map(\.ports) == [[3000]])
    }

    @Test func folderWithTheSameBeginningIsAnotherFolder() {
        let states = [state([branch("login") { $0.worktree = folder("/code/shop") }])]
        #expect(WorkList.items(states, remote: [:], servers: [server("/code/shop-old")]).first?.servers.isEmpty == true)
    }

    @Test func cleanDefaultBranchAppearsOnlyWithAServer() {
        let main = branch("main") { $0.isDefault = true; $0.worktree = folder("/code/shop", main: true) }
        #expect(WorkList.items([state([main])], remote: [:], servers: []).isEmpty)
        #expect(WorkList.items([state([main])], remote: [:], servers: [server("/code/shop")]).count == 1)
    }

    @Test func mergedBranchWithoutAFolderDisappears() {
        let gone = branch("gone") { $0.worktree = nil }
        let remote = [slug: ["gone": RemoteBranch(pullRequest: pull { $0.state = .merged })]]
        #expect(WorkList.items([state([gone])], remote: remote, servers: []).isEmpty)
        #expect(WorkList.items([state([gone])], remote: [:], servers: []).count == 1)
    }
}
