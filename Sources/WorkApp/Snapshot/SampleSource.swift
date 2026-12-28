import Foundation
import WorkCore
import WorkSystem

final class SampleSource: WorkSource, @unchecked Sendable {
    var hasGit = true
    var states: [RepositoryState]
    var remote: [GitHubSlug: [String: RemoteBranch]]
    var servers: [LocalServer]
    var tools: [LocalServer] = []
    var agents: [AgentPresence]
    var usage: [String: SessionUsage] = [:]
    var gitHubAccess = GitHubReader.Access.ready
    var problem: GitHubReader.Problem?
    var reviews: [CloseReview]
    var stopOutcome = ServerStopper.Outcome.stopped
    var closeOutcome = WorktreeCloser.Outcome.closed(.untouched)
    var beforeAgents: (@Sendable () async -> Void)?
    var beforeReview: (@Sendable (WorkItem) async -> Void)?
    var beforeState: (@Sendable (Repository) async -> Void)?
    private(set) var log: [String] = []

    init(
        states: [RepositoryState] = [], remote: [GitHubSlug: [String: RemoteBranch]] = [:], servers: [LocalServer] = [],
        agents: [AgentPresence] = [], reviews: [CloseReview] = []
    ) {
        self.states = states
        self.remote = remote
        self.servers = servers
        self.agents = agents
        self.reviews = reviews
    }

    var elsewhere: [RepositoryState] = []

    func repositories(in search: RepositorySearch) async -> [Repository] { states.map(\.repository) }

    func repository(containing path: String, in search: RepositorySearch) async -> Repository? {
        elsewhere.first { state in state.branches.contains { $0.worktree.map { WorkList.contains(path, in: $0.path) } ?? false } }?.repository
    }

    var denied: [String] = []
    var areAgentsRead = true

    func deniedFolders(in search: RepositorySearch) async -> [String] { denied }

    func state(of repository: Repository, in search: RepositorySearch) async throws -> RepositoryState {
        await beforeState?(repository)
        guard let found = (states + elsewhere).first(where: { $0.repository == repository }) else { throw CocoaError(.fileNoSuchFile) }
        return found
    }

    func access() async -> GitHubReader.Access { gitHubAccess }

    func branches(_ names: [String], in repository: GitHubSlug) async throws -> [String: RemoteBranch] {
        if let problem { throw problem }
        return remote[repository] ?? [:]
    }

    func scan(inside directories: [String]) async -> ServerScanner.Reading { ServerScanner.Reading(servers: servers, tools: tools) }

    func agents(near directories: [String], thorough: Bool) async -> AgentReading {
        await beforeAgents?()
        return AgentReading(agents: agents, isComplete: areAgentsRead)
    }

    func usage(ofSession id: String) async -> SessionUsage? { usage[id] }

    var canOpen = true

    func open(_ agent: AgentPresence) async -> Bool {
        log.append("open \(agent.rowID)")
        return canOpen
    }

    func reviewClose(of item: WorkItem) async -> CloseReview {
        log.append("review")
        await beforeReview?(item)
        guard reviews.count > 1 else {
            return reviews.first ?? CloseReview(path: "", branch: nil, head: "", blockers: [.changedOnDisk], ignored: [])
        }
        return reviews.removeFirst()
    }

    func close(_ item: WorkItem, confirmed review: CloseReview, removingBranch: Bool) async -> WorktreeCloser.Outcome {
        log.append(removingBranch ? "close with branch" : "close")
        return closeOutcome
    }

    var lanes: [KeptLane] = []
    var plan = Result<RestorePlan, RestoreProblem>.success(RestorePlan())
    var restoreProblem: RestoreProblem?
    var eraseProblem: KeepProblem?

    func keptLanes() async -> [KeptLane] { lanes }

    func tidyLanes() async { log.append("tidy") }

    func erase(_ lane: KeptLane) async -> KeepProblem? {
        log.append("erase \(lane.branch)")
        if eraseProblem == nil { lanes.removeAll { $0.id == lane.id } }
        return eraseProblem
    }

    func reviewRestore(of lane: KeptLane) async -> Result<RestorePlan, RestoreProblem> { plan }

    func restore(_ lane: KeptLane, confirmed plan: RestorePlan) async -> RestoreProblem? {
        log.append("restore \(lane.branch)")
        if restoreProblem == nil, let index = lanes.firstIndex(where: { $0.id == lane.id }) { lanes[index].state = .restored }
        return restoreProblem
    }

    func stop(_ server: LocalServer, force: Bool) async -> ServerStopper.Outcome {
        log.append(force ? "force \(server.name)" : "stop \(server.name)")
        if stopOutcome == .stopped { servers.removeAll { $0.identity == server.identity } }
        return stopOutcome
    }
}
