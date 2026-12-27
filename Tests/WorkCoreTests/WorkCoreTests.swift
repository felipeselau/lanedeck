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

@Suite struct AgentTests {
    private func agent(_ activity: AgentActivity, _ kind: AgentKind = .claudeCode, in path: String = "/code/shop-login") -> AgentPresence {
        AgentPresence(kind: kind, activity: activity, workingDirectory: path)
    }

    private func items(_ branches: [BranchState], _ agents: [AgentPresence]) -> [WorkItem] {
        let state = RepositoryState(repository: repository, defaultBranch: "main", hasRemote: true, github: slug, branches: branches)
        return WorkList.items([state], remote: [slug: ["broken": RemoteBranch(checks: .failed(["test"]))]], servers: [], agents: agents)
    }

    @Test func waitingAgentComesBeforeEverythingElse() {
        let found = items([
            branch("broken") { $0.lastCommit = date(9); $0.worktree = folder("/a") },
            branch("asks") { $0.worktree = folder("/b") },
        ], [agent(.waiting(.permission), in: "/b/src")])
        #expect(found.map(\.branch.name) == ["asks", "broken"])
        #expect(found[0].nextStep == .answerAgent(.claudeCode, .permission))
        #expect(found[0].section == .attention)
    }

    @Test func workingAgentReplacesTheLocalStepButNotAFailure() {
        let found = items([
            branch("a") { $0.worktree = folder("/a"); $0.worktree?.changed = 2 }, branch("broken") { $0.worktree = folder("/b") },
        ], [agent(.working, in: "/a"), agent(.working, in: "/b")])
        #expect(found.first { $0.branch.name == "a" }?.nextStep == .agentWorking(.claudeCode))
        #expect(found.first { $0.branch.name == "broken" }?.nextStep == .fixChecks(["test"]))
    }

    @Test(arguments: [AgentActivity.working, .waiting(.input), .idle, .open])
    func folderWithAnAgentIsNeverClosable(_ activity: AgentActivity) {
        let found = items([branch { $0.integration = .integrated }], [agent(activity)])
        #expect(found.count == 1)
        #expect(found[0].section != .closable)
        #expect(found[0].nextStep != .close)
    }

    @Test func cleanDefaultBranchAppearsWhileAnAgentIsThere() {
        let main = branch("main") { $0.isDefault = true; $0.worktree = folder("/code/shop", main: true) }
        #expect(items([main], []).isEmpty)
        #expect(items([main], [agent(.idle, in: "/code/shop")]).count == 1)
    }

    @Test func presenceAloneIsNotShownAsWork() {
        #expect(items([branch()], [agent(.open, .codex)])[0].nextStep == .openPullRequest)
    }

    @Test func agentAboveTheRepositoriesBelongsToNoBranch() {
        #expect(items([branch()], [agent(.working, in: "/code")])[0].agents.isEmpty)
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

@Suite struct ServerListTests {
    private func server(_ pid: Int32, _ name: String, _ ports: [Int], _ folder: String) -> LocalServer {
        LocalServer(
            identity: ProcessIdentity(pid: pid, startSeconds: 1, startMicroseconds: 0, command: name), name: name, ports: ports,
            workingDirectory: folder, usage: ServerUsage(cpu: nil, memory: 0)
        )
    }

    @Test func thePortToOpenComesBeforeTemporaryAndInspectorPorts() {
        #expect(ServerList.ordered([9229, 25006, 57929]) == [25006, 57929, 9229])
    }

    @Test func helpersOfAShownServerAreLeftOut() {
        let all = [server(1, "wrangler", [4330, 9230], "/a"), server(2, "wrangler", [62325], "/a"), server(3, "node", [62400], "/a")]
        #expect(ServerList.withoutHelpers(all).map(\.identity.pid) == [1, 3])
    }

    @Test func aServerThatOnlyHasATemporaryPortStays() {
        let all = [server(1, "wrangler", [4330], "/a"), server(2, "wrangler", [62325], "/b")]
        #expect(ServerList.withoutHelpers(all).count == 2)
    }
}

@Suite struct BoardTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let repository = Repository(commonDirectory: "/r/.git", name: "r")

    private func branch(_ name: String, days: Double, changed: Int = 0, conflicted: Int = 0, folder: Bool = true) -> BranchState {
        BranchState(
            name: name, head: name, lastCommit: now.addingTimeInterval(-days * 86400),
            worktree: folder ? WorktreeState(path: "/r-\(name)", isMain: false, changed: changed, conflicted: conflicted) : nil
        )
    }

    private func group(_ branches: [BranchState], servers: [LocalServer] = [], agents: [AgentPresence] = []) -> RepositoryGroup {
        let state = RepositoryState(repository: repository, defaultBranch: "main", hasRemote: true, branches: branches)
        return WorkList.groups([state], remote: [:], servers: servers, agents: agents, now: now)[0]
    }

    @Test func onlyMoreThanTwoWeeksWithoutActivityIsInactive() {
        let found = group([branch("recent", days: 13.9), branch("old", days: 14.1), branch("older", days: 40, folder: false)])
        #expect(found.current.map(\.branch.name) == ["recent"])
        #expect(found.inactive.map(\.branch.name) == ["old", "older"])
    }

    @Test func anOldBranchThatStillMattersIsNeverFoldedAway() {
        let server = LocalServer(
            identity: ProcessIdentity(pid: 1, startSeconds: 1, startMicroseconds: 0, command: "vite"), name: "vite", ports: [1],
            workingDirectory: "/r-served", usage: ServerUsage(cpu: nil, memory: 0)
        )
        let found = group(
            [
                branch("unsaved", days: 40, changed: 1), branch("served", days: 41), branch("agent", days: 42),
                branch("conflict", days: 43, conflicted: 1), branch("old", days: 44),
            ],
            servers: [server], agents: [AgentPresence(kind: .codex, activity: .open, workingDirectory: "/r-agent/src")]
        )
        #expect(found.current.map(\.branch.name) == ["unsaved", "served", "agent"])
        #expect(found.attention.map(\.branch.name) == ["conflict"])
        #expect(found.inactive.map(\.branch.name) == ["old"])
    }

    @Test func anOldBranchWithCommitsNotPushedIsNeverFoldedAway() {
        var local = branch("local", days: 40, folder: false)
        local.unpushed = 2
        let found = group([local, branch("old", days: 40)])
        #expect(found.current.map(\.branch.name) == ["local"])
        #expect(found.inactive.map(\.branch.name) == ["old"])
    }

    @Test func aDefaultBranchWithOnlyCommitsToPullIsNotInProgress() {
        var main = branch("main", days: 1)
        main.isDefault = true
        main.behind = 3
        let quiet = group([main])
        #expect(quiet.current.isEmpty)
        #expect(quiet.quiet.map(\.branch.name) == ["main"])
        main.unpushed = 1
        #expect(group([main]).current.count == 1)
        var topic = branch("topic", days: 1)
        topic.behind = 3
        #expect(group([topic]).current.count == 1)
    }

    @Test func aPullRequestReadyToMergeIsNotAnAlarm() {
        let slug = GitHubSlug(owner: "a", name: "b")
        let state = RepositoryState(
            repository: repository, defaultBranch: "main", hasRemote: true, github: slug, branches: [branch("ready", days: 1)]
        )
        let request = PullRequest(number: 1, title: "", url: slug.url, state: .open, head: "ready", base: "main", review: .approved)
        let remote = [slug: ["ready": RemoteBranch(pullRequest: request, checks: .passed, checkedCommit: "ready")]]
        let found = WorkList.groups([state], remote: remote, servers: [], now: now)[0]
        #expect(found.current.first?.nextStep == .merge)
        #expect(found.attention.isEmpty)
    }

    @Test func looseFilesAreListedBeforeFolders() {
        let entries = [("a-cache", true), (".env.local", false), ("node_modules", true), ("z.key", false)]
        var ignored = entries.map { IgnoredEntry(path: $0, isDirectory: $1) }
        ignored[2].recipe = "package.json"
        let review = CloseReview(path: "/r", branch: "b", head: "h", blockers: [], ignored: ignored)
        #expect(review.kept.map(\.path) == [".env.local", "z.key", "a-cache"])
        #expect(review.left.map(\.path) == ["node_modules"])
    }

    @Test func aRecentEditKeepsAnOldBranchInView() {
        var edited = branch("edited", days: 40)
        edited.worktree?.lastEdit = now.addingTimeInterval(-3600)
        #expect(group([edited]).inactive.isEmpty)
    }

    @Test func anAgentIsOnlyWorkingOrWaitingWhenItSaysSo() {
        func side(_ activity: AgentActivity) -> AgentGroup { AgentPresence(kind: .codex, activity: activity, workingDirectory: "/r").group }
        #expect(side(.waiting(.permission)) == .waiting)
        #expect(side(.working) == .working)
        #expect(side(.idle) == .stopped)
        #expect(side(.failed) == .failed)
        #expect(side(.open) == .unknown)
    }
}

@Suite struct PeriodTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Sao_Paulo")!
        return calendar
    }()

    private static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute))!
    }

    private func branch(_ name: String, _ date: Date, _ change: (inout BranchState) -> Void = { _ in }) -> BranchState {
        var state = BranchState(name: name, head: name, lastCommit: date, worktree: WorktreeState(path: "/r/\(name)", isMain: false))
        change(&state)
        return state
    }

    private func group(_ branches: [BranchState], servers: [LocalServer] = [], agents: [AgentPresence] = []) -> RepositoryGroup {
        let state = RepositoryState(
            repository: Repository(commonDirectory: "/r/.git", name: "r"), defaultBranch: "main", hasRemote: true, branches: branches
        )
        return WorkList.groups([state], remote: [:], servers: servers, agents: agents, now: Self.date(31, 9))[0]
    }

    private func fits(_ group: RepositoryGroup, _ period: ActivityPeriod = .today) -> Bool {
        group.fits(period, now: Self.date(31, 9), calendar: Self.calendar)
    }

    @Test(arguments: [
        (ActivityPeriod.today, date(31, 0)), (.threeDays, date(29, 0)), (.sevenDays, date(25, 0)), (.thirtyDays, date(2, 0)),
    ])
    func aPeriodStartsAtLocalMidnightAndCountsToday(period: ActivityPeriod, start: Date) {
        #expect(period.start(now: Self.date(31, 9), calendar: Self.calendar) == start)
        #expect(fits(group([branch("in", start)]), period))
        #expect(!fits(group([branch("out", start.addingTimeInterval(-1))]), period))
    }

    @Test func midnightEndsToday() {
        let edited = group([branch("late", Self.date(30, 23, 59))])
        #expect(edited.fits(.today, now: Self.date(30, 23, 59), calendar: Self.calendar))
        #expect(!edited.fits(.today, now: Self.date(31, 0), calendar: Self.calendar))
    }

    @Test func alwaysFitsEverything() { #expect(fits(group([branch("old", .distantPast)]), .always)) }

    @Test func aRepositoryKeepsAllItsBranchesWhenOneIsRecent() {
        let found = group([branch("recent", Self.date(31, 8)), branch("old", Self.date(1, 9))])
        #expect(fits(found))
        #expect(found.items.count == 2)
    }

    @Test func whatNeedsThePersonOrIsOpenIsNeverFolded() {
        let old = Self.date(1, 9)
        let server = LocalServer(
            identity: ProcessIdentity(pid: 1, startSeconds: 1, startMicroseconds: 0, command: "vite"), name: "vite", ports: [1],
            workingDirectory: "/r/old", usage: ServerUsage(cpu: nil, memory: 0)
        )
        #expect(!fits(group([branch("old", old)])))
        #expect(fits(group([branch("old", old) { $0.worktree?.conflicted = 1 }])))
        #expect(fits(group([branch("old", old)], servers: [server])))
        #expect(fits(group([branch("old", old)], agents: [AgentPresence(kind: .codex, activity: .open, workingDirectory: "/r/old")])))
        #expect(fits(RepositoryGroup(repository: Repository(commonDirectory: "/x/.git", name: "x"), isReadable: false)))
    }

    @Test func oldUnsavedWorkIsFoldedButCounted() {
        let old = Self.date(1, 9)
        for change in [{ $0.worktree?.changed = 1 }, { $0.worktree?.untracked = 1 }, { $0.unpushed = 1 }] as [(inout BranchState) -> Void] {
            let found = group([branch("old", old, change)])
            #expect(!fits(found))
            #expect(found.isUnsaved)
        }
        #expect(!group([branch("old", old)]).isUnsaved)
    }

    @Test func activityIsWhatWasDoneHereNotTheDateOfTheCommit() {
        let old = Self.date(1, 9), today = Self.date(31, 8)
        #expect(fits(group([branch("created today", old) { $0.worktree?.lastMove = today }])))
        #expect(fits(group([branch("moved today", old) { $0.lastMove = today }])))
        #expect(!fits(group([branch("pulled today", today) { $0.worktree?.lastMove = old }])))
        #expect(fits(group([branch("edited today", old) { $0.worktree?.lastEdit = today }])))
    }
}

@Suite struct RepositoryNameTests {
    private func names(_ folders: String...) -> [String] {
        let repositories = folders.map { Repository(at: $0) }
        let found = RepositoryNames.distinct(repositories)
        return repositories.compactMap { found[$0.id] }
    }

    @Test func onlyRepositoriesWithTheSameNameGetTheFolderAbove() {
        #expect(names("/code/aurora/api/.git", "/code/borealis/api/.git", "/code/web/.git") == ["aurora/api", "borealis/api", "web"])
    }

    @Test func moreFoldersAreAddedUntilTheNamesDiffer() {
        #expect(names("/one/team/api/.git", "/two/team/api/.git") == ["one/team/api", "two/team/api"])
        #expect(names("/one/team/api/.git", "/two/team/api/.git", "/two/other/api/.git") == ["one/team/api", "two/team/api", "other/api"])
    }

    @Test func aBareRepositoryAndARepeatedOneAreHandled() {
        #expect(names("/code/api.git", "/code/api.git") == ["api", "api"])
    }
}
