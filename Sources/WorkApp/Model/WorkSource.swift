import AppKit
import WorkCore
import WorkSystem

protocol WorkSource: Sendable {
    var hasGit: Bool { get }
    func repositories(in search: RepositorySearch) async -> [Repository]
    func repository(containing path: String, in search: RepositorySearch) async -> Repository?
    func deniedFolders(in search: RepositorySearch) async -> [String]
    func state(of repository: Repository, in search: RepositorySearch) async throws -> RepositoryState
    func access() async -> GitHubReader.Access
    func branches(_ names: [String], in repository: GitHubSlug) async throws -> [String: RemoteBranch]
    func scan(inside directories: [String]) async -> ServerScanner.Reading
    func agents(near directories: [String], thorough: Bool) async -> AgentReading
    func usage(ofSession id: String) async -> SessionUsage?
    func open(_ agent: AgentPresence) async -> Bool
    func reviewClose(of item: WorkItem) async -> CloseReview
    func close(_ item: WorkItem, confirmed review: CloseReview, removingBranch: Bool) async -> WorktreeCloser.Outcome
    func keptLanes() async -> [KeptLane]
    func tidyLanes() async
    func erase(_ lane: KeptLane) async -> KeepProblem?
    func reviewRestore(of lane: KeptLane) async -> Result<RestorePlan, RestoreProblem>
    func restore(_ lane: KeptLane, confirmed plan: RestorePlan) async -> RestoreProblem?
    func stop(_ server: LocalServer, force: Bool) async -> ServerStopper.Outcome
}

struct MacSource: WorkSource {
    private let git = GitReader()
    private let github = GitHubReader()
    private let scanner = ServerScanner()
    private let agentReader = AgentReader()
    private let usageReader = ClaudeUsageReader()
    private let store = LaneStore(
        root: URL.applicationSupportDirectory.appending(path: Bundle.main.bundleIdentifier ?? "com.felipeselau.lanedeck").appending(path: "Removed Folders")
    )

    var hasGit: Bool { git != nil }

    func repositories(in search: RepositorySearch) async -> [Repository] { await git?.repositories(in: search) ?? [] }

    func repository(containing path: String, in search: RepositorySearch) async -> Repository? {
        await git?.repository(containing: path, in: search)
    }

    func deniedFolders(in search: RepositorySearch) async -> [String] { await git?.deniedFolders(in: search) ?? [] }

    func state(of repository: Repository, in search: RepositorySearch) async throws -> RepositoryState {
        guard let git else { throw CocoaError(.executableNotLoadable) }
        return try await git.state(of: repository, in: search)
    }

    func access() async -> GitHubReader.Access { github.isInstalled ? .ready : .notInstalled }

    func branches(_ names: [String], in repository: GitHubSlug) async throws -> [String: RemoteBranch] {
        try await github.branches(names, in: repository)
    }

    func scan(inside directories: [String]) async -> ServerScanner.Reading { await scanner.scan(inside: directories) }

    func agents(near directories: [String], thorough: Bool) async -> AgentReading {
        await agentReader.reading(near: directories, thorough: thorough)
    }

    func usage(ofSession id: String) async -> SessionUsage? { await usageReader.usage(ofSession: id) }

    @MainActor
    func open(_ agent: AgentPresence) async -> Bool {
        guard let host = AgentLocator().app(of: agent), let app = NSRunningApplication(processIdentifier: host.pid),
              app.bundleIdentifier == host.bundle else { return false }
        if app.isHidden { app.unhide() }
        NSApp.yieldActivation(to: app)
        return app.activate(from: .current)
    }

    func reviewClose(of item: WorkItem) async -> CloseReview {
        guard let git else {
            return CloseReview(path: "", branch: nil, head: "", blockers: [.changedOnDisk], ignored: [])
        }
        return await git.reviewClose(of: item)
    }

    func close(_ item: WorkItem, confirmed review: CloseReview, removingBranch: Bool) async -> WorktreeCloser.Outcome {
        guard let git else { return .refused(review) }
        return await WorktreeCloser(reader: git, store: store).close(item, confirmed: review, removingBranch: removingBranch)
    }

    func keptLanes() async -> [KeptLane] { await store.lanes() }

    func tidyLanes() async { await store.tidy(with: git) }

    func erase(_ lane: KeptLane) async -> KeepProblem? { await store.erase(lane.id) }

    func reviewRestore(of lane: KeptLane) async -> Result<RestorePlan, RestoreProblem> {
        guard let git else { return .failure(.other("git")) }
        return await LaneRestorer(reader: git, store: store).review(lane)
    }

    func restore(_ lane: KeptLane, confirmed plan: RestorePlan) async -> RestoreProblem? {
        guard let git else { return .other("git") }
        return await LaneRestorer(reader: git, store: store).restore(lane.id, confirmed: plan)
    }

    func stop(_ server: LocalServer, force: Bool) async -> ServerStopper.Outcome {
        await ServerStopper().stop(server, force: force)
    }
}
