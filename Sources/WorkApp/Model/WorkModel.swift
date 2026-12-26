import Foundation
import Observation
import WorkCore
import WorkSystem

@MainActor
@Observable
final class WorkModel {
    enum Page: Equatable {
        case list
        case reviewing(WorkItem)
        case close(CloseRequest)
    }

    struct CloseRequest: Equatable {
        var item: WorkItem
        var review: CloseReview
        var tools: [LocalServer] = []
        var agentsAbove: [AgentPresence] = []
        var wasUpdated = false
        var isWorking = false
    }

    enum Notice: Equatable {
        case closed(String)
        case serverStopped(String)
        case serverStillRunning(LocalServer)
        case serverChanged
        case serverNotAllowed
        case closeFailed(String)
    }

    let preferences: Preferences
    private(set) var items: [WorkItem] = []
    private(set) var unattached: [AgentPresence] = []
    private(set) var hasLoaded = false
    private(set) var isRefreshing = false
    private(set) var access: GitHubReader.Access?
    private(set) var problems: [GitHubSlug: GitHubReader.Problem] = [:]
    private(set) var unreadable: [Repository] = []
    private(set) var stopping: Set<ProcessIdentity> = []
    var page = Page.list
    var expanded: WorkItem.ID?
    var stopRequest: ProcessIdentity?
    var notice: Notice?

    var hasGit: Bool { source.hasGit }
    var attentionCount: Int { items.count { $0.section == .attention } }

    @ObservationIgnored private let source: WorkSource
    @ObservationIgnored private var repositories: [Repository] = []
    @ObservationIgnored private var states: [String: RepositoryState] = [:]
    @ObservationIgnored private var remote: [GitHubSlug: [String: RemoteBranch]] = [:]
    @ObservationIgnored private var reading = ServerScanner.Reading(servers: [], tools: [])
    @ObservationIgnored private var agents: [AgentPresence] = []
    @ObservationIgnored private var current: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var discoveredAt = Date.distantPast
    @ObservationIgnored private var localAt = Date.distantPast
    @ObservationIgnored private var remoteAt = Date.distantPast

    init(source: WorkSource, preferences: Preferences) {
        self.source = source
        self.preferences = preferences
    }

    func rootsChanged() async {
        generation += 1
        current?.cancel()
        current = nil
        repositories = []
        states = [:]
        remote = [:]
        problems = [:]
        unreadable = []
        reading = ServerScanner.Reading(servers: [], tools: [])
        agents = []
        items = []
        unattached = []
        hasLoaded = false
        await refresh(everything: true)
    }

    func refresh(everything: Bool = false, now: Date = .now) async {
        if let current { return await current.value }
        let task = Task { await load(everything: everything, now: now) }
        current = task
        isRefreshing = true
        await task.value
        if current == task {
            current = nil
            isRefreshing = false
        }
    }

    func refreshActivity(thorough: Bool = true) async {
        let run = generation
        let folders = folders
        let roots = preferences.roots.map { $0.resolvingSymlinksInPath().path }
        async let present = source.agents(near: folders + roots, thorough: thorough)
        let servers = await source.scan(inside: folders)
        guard run == generation else { return }
        reading = servers
        rebuild()
        var agents = await present
        guard run == generation else { return }
        let known = Dictionary(self.agents.compactMap { agent in agent.session.map { ($0, agent.usage) } }) { $1 }
        for index in agents.indices { agents[index].usage = agents[index].session.flatMap { known[$0] ?? nil } }
        self.agents = agents
        rebuild()
        guard thorough else { return }
        for index in agents.indices {
            if let session = agents[index].session { agents[index].usage = await source.usage(ofSession: session) }
        }
        guard run == generation else { return }
        self.agents = agents
        rebuild()
    }

    func tick(now: Date = .now) async {
        guard current == nil else { return }
        if now.timeIntervalSince(localAt) > 15 { return await refresh(now: now) }
        await refreshActivity()
    }

    func restAgents() async {
        guard current == nil, hasLoaded, !states.isEmpty else { return }
        await refreshActivity(thorough: false)
    }

    private var folders: [String] { states.values.flatMap { $0.branches.compactMap { $0.worktree?.path } } }

    private var isWaitingForChecks: Bool { remote.values.contains { $0.values.contains { $0.checks == .running } } }

    private func load(everything: Bool, now: Date) async {
        let run = generation
        guard hasGit, !preferences.roots.isEmpty else {
            hasLoaded = true
            return
        }
        if everything || now.timeIntervalSince(discoveredAt) > 300 {
            let found = await source.repositories(in: preferences.roots)
            guard run == generation else { return }
            repositories = found
            discoveredAt = now
        }
        if everything || now.timeIntervalSince(localAt) > 3 {
            await loadStates(run)
            guard run == generation else { return }
            localAt = now
        }
        hasLoaded = true
        await refreshActivity()
        guard run == generation else { return }
        if everything || now.timeIntervalSince(remoteAt) > (isWaitingForChecks ? 30 : 90) {
            await loadRemote(run)
            if run == generation { remoteAt = now }
        }
    }

    private func loadStates(_ run: Int) async {
        let source = source
        var found: [String: RepositoryState] = [:]
        var failed: [Repository] = []
        await withTaskGroup(of: (Repository, RepositoryState?).self) { group in
            for repository in repositories {
                group.addTask { (repository, try? await source.state(of: repository)) }
            }
            for await (repository, state) in group {
                if let state { found[repository.id] = state } else { failed.append(repository) }
                guard !hasLoaded, run == generation else { continue }
                states = found
                rebuild()
            }
        }
        guard run == generation else { return }
        states = found
        unreadable = failed.sorted { $0.name < $1.name }
        rebuild()
    }

    private func loadRemote(_ run: Int) async {
        var wanted: [GitHubSlug: Set<String>] = [:]
        for state in states.values {
            guard let slug = state.github else { continue }
            wanted[slug, default: []].formUnion(state.branches.filter { !$0.isDefault }.compactMap(\.name))
        }
        wanted = wanted.filter { !$0.value.isEmpty }
        guard !wanted.isEmpty else { return }
        let access = await source.access()
        guard run == generation else { return }
        guard access != .notInstalled else {
            self.access = access
            remote = [:]
            return rebuild()
        }
        let source = source
        await withTaskGroup(of: (GitHubSlug, Result<[String: RemoteBranch], Error>).self) { group in
            for (slug, names) in wanted {
                group.addTask {
                    do { return (slug, .success(try await source.branches(names.sorted(), in: slug))) } catch { return (slug, .failure(error)) }
                }
            }
            for await (slug, result) in group where run == generation {
                switch result {
                case .success(let found):
                    let known = (remote[slug] ?? [:]).filter { wanted[slug]?.contains($0.key) == true }
                    remote[slug] = known.merging(found) { $1 }
                    problems[slug] = nil
                case .failure(let error):
                    let problem = error as? GitHubReader.Problem ?? .other("")
                    problems[slug] = problem
                    if problem == .noAccess || problem == .signedOut { remote[slug] = nil }
                }
                rebuild()
            }
        }
        guard run == generation else { return }
        self.access = wanted.keys.contains { problems[$0] == .signedOut } ? .signedOut : .ready
        rebuild()
    }

    private func rebuild() {
        let ordered = repositories.compactMap { states[$0.id] }
        let fresh = WorkList.items(ordered, remote: remote, servers: reading.servers, agents: agents)
        if fresh != items { items = fresh }
        let loose = agents.filter { owner(of: $0.workingDirectory) == nil }.sorted { $0.rank < $1.rank }
        if loose != unattached { unattached = loose }
        if let stopRequest, !reading.servers.contains(where: { $0.identity == stopRequest }) { self.stopRequest = nil }
    }

    func panelClosed() {
        stopRequest = nil
        if case .close(let request) = page, request.isWorking { return }
        page = .list
    }

    func stop(_ server: LocalServer, force: Bool = false) async {
        guard !stopping.contains(server.identity) else { return }
        stopRequest = nil
        stopping.insert(server.identity)
        let outcome = await source.stop(server, force: force)
        stopping.remove(server.identity)
        notice = switch outcome {
        case .stopped: .serverStopped(server.name)
        case .stillRunning: .serverStillRunning(server)
        case .changed: .serverChanged
        case .notAllowed: .serverNotAllowed
        }
        await refreshActivity()
    }

    func askToClose(_ item: WorkItem) async {
        notice = nil
        page = .reviewing(item)
        await showReview(of: item, wasUpdated: false)
    }

    private func showReview(of item: WorkItem, wasUpdated: Bool) async {
        let request = await makeRequest(for: item, wasUpdated: wasUpdated)
        guard page != .list else { return }
        page = .close(request)
    }

    private func makeRequest(for item: WorkItem, wasUpdated: Bool = false) async -> CloseRequest {
        var review = await source.reviewClose(of: item)
        let path = item.branch.worktree?.path ?? ""
        let near = folders + preferences.roots.map { $0.resolvingSymlinksInPath().path }
        async let present = source.agents(near: near, thorough: true)
        let reading = await source.scan(inside: folders)
        let agents = await present
        var fresh = item
        fresh.servers = reading.servers.filter { owner(of: $0.workingDirectory) == path }
        fresh.agents = agents.filter { owner(of: $0.workingDirectory) == path }
        for kind in AgentKind.allCases where fresh.agents.contains(where: { $0.kind == kind }) { review.blockers.append(.agentInUse(kind)) }
        let tools = reading.tools.filter { owner(of: $0.workingDirectory) == path }
        let above = agents.filter { $0.workingDirectory != path && WorkList.contains(path, in: $0.workingDirectory) }
        return CloseRequest(item: fresh, review: review, tools: tools, agentsAbove: above, wasUpdated: wasUpdated)
    }

    private func owner(of directory: String) -> String? {
        folders.filter { WorkList.contains(directory, in: $0) }.max { $0.count < $1.count }
    }

    func confirmClose() async {
        guard case .close(var request) = page, request.review.isAllowed, !request.isWorking else { return }
        request.isWorking = true
        page = .close(request)
        let latest = await makeRequest(for: request.item)
        guard latest.review.isAllowed, Self.isSame(latest, request) else {
            var updated = latest
            updated.wasUpdated = true
            page = .close(updated)
            return
        }
        for server in request.item.servers {
            let outcome = await source.stop(server, force: false)
            guard outcome == .stopped else {
                notice = outcome == .stillRunning ? .serverStillRunning(server) : .serverChanged
                page = .list
                await refreshActivity()
                return
            }
        }
        switch await source.close(request.item, confirmed: request.review) {
        case .closed:
            notice = .closed(request.item.branch.name ?? request.item.repository.name)
            page = .list
            if expanded == request.item.id { expanded = nil }
            states[request.item.repository.id]?.branches.removeAll { $0.worktree?.path == request.review.path }
            rebuild()
            localAt = .distantPast
            await refresh()
        case .refused:
            await showReview(of: request.item, wasUpdated: true)
        case .failed(let reason):
            notice = .closeFailed(reason)
            page = .list
            await refreshActivity()
        }
    }

    private static func isSame(_ left: CloseRequest, _ right: CloseRequest) -> Bool {
        left.review.path == right.review.path && left.review.branch == right.review.branch && left.review.head == right.review.head
            && left.review.blockers == right.review.blockers && left.review.ignored.map(\.path) == right.review.ignored.map(\.path)
            && Set(left.item.servers.map(\.identity)) == Set(right.item.servers.map(\.identity))
            && Set(left.agentsAbove.map(\.workingDirectory)).isSubset(of: right.agentsAbove.map(\.workingDirectory))
    }

    func cancelClose() {
        if case .close(let request) = page, request.isWorking { return }
        page = .list
    }
}
