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

    enum Source: CaseIterable { case repositories, agents, gitHub }

    enum Tab: Int, CaseIterable { case repositories, agents, servers }

    struct Linked<Value: Equatable>: Equatable {
        var value: Value
        var item: WorkItem?
    }

    enum Notice: Equatable {
        case closed(String)
        case serverStopped(String)
        case serverStillRunning(LocalServer)
        case serverChanged
        case serverNotAllowed
        case closeFailed(String)
        case agentNotFound(String)
    }

    let preferences: Preferences
    private(set) var items: [WorkItem] = []
    private(set) var groups: [RepositoryGroup] = []
    private(set) var fitting: Set<Repository.ID> = []
    private(set) var showsOthers = false
    private(set) var agentRows: [Linked<AgentPresence>] = []
    private(set) var serverRows: [Linked<LocalServer>] = []
    private(set) var revealed: AnyHashable?
    var tab = Tab.repositories
    private(set) var hasReadAgents = false
    private(set) var hasReadServers = false
    private(set) var haveAgentsAnswered = false
    private(set) var hasGitHubAnswered = false
    private(set) var denied: [String] = []
    private var openChoices: [String: Bool] = [:]
    private(set) var hasLoaded = false
    private(set) var isRefreshing = false
    private(set) var access: GitHubReader.Access?
    private(set) var problems: [GitHubSlug: GitHubReader.Problem] = [:]
    private(set) var unreadable: [Repository] = []
    private(set) var stopping: Set<ProcessIdentity> = []
    var page = Page.list
    var isWelcoming = false
    var expanded: WorkItem.ID?
    var expandedAgent: String?
    var expandedServer: ProcessIdentity?
    var stopRequest: ProcessIdentity?
    var notice: Notice?

    var hasGit: Bool { source.hasGit }
    var shown: [RepositoryGroup] { groups.filter { fitting.contains($0.id) } }
    var others: [RepositoryGroup] {
        let rest = groups.filter { !fitting.contains($0.id) }
        return rest.filter(\.isUnsaved) + rest.filter { !$0.isUnsaved }
    }
    var period: ActivityPeriod {
        get { preferences.period }
        set {
            preferences.period = newValue
            showsOthers = false
            fit(keeping: [])
        }
    }
    var areAllHidden: Bool { groups.isEmpty && preferences.known.contains(where: preferences.hidden.contains) }
    var attention: [WorkItem] { items.filter { $0.section == .attention } }
    var blocked: [WorkItem] { attention.filter { !$0.nextStep.isAgentWaiting } }
    var waiting: [WorkItem] { attention.filter(\.nextStep.isAgentWaiting) }
    var unchecked: [Source] {
        Source.allCases.filter { source in
            switch source {
            case .repositories: !hasGit || !hasLoaded || !unreadable.isEmpty
            case .agents: !hasReadAgents || !haveAgentsAnswered
            case .gitHub: !hasGitHubAnswered
            }
        }
    }
    var looseWaiting: [AgentPresence] { unattached.filter(\.isWaiting) }
    var unattached: [AgentPresence] { agentRows.filter { $0.item == nil }.map(\.value) }
    var attentionCount: Int { attention.count + looseWaiting.count }

    @ObservationIgnored var announce: (String) -> Void = { _ in }
    @ObservationIgnored var alert: (AlertWatch.Change) -> Void = { _ in }
    @ObservationIgnored private var watch = AlertWatch()
    @ObservationIgnored private var asking: Set<String>?
    @ObservationIgnored private let source: WorkSource
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var isPanelOpen = false
    @ObservationIgnored private var reviewTurn = 0
    @ObservationIgnored private var repositories: [Repository] = []
    @ObservationIgnored private var states: [String: RepositoryState] = [:]
    @ObservationIgnored private var remote: [GitHubSlug: [String: RemoteBranch]] = [:]
    @ObservationIgnored private var reading = ServerScanner.Reading(servers: [], tools: [])
    @ObservationIgnored private var agents: [AgentPresence] = []
    @ObservationIgnored private var current: Task<Void, Never>?
    @ObservationIgnored private var wantsEverything = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var discoveredAt = Date.distantPast
    @ObservationIgnored private var localAt = Date.distantPast
    @ObservationIgnored private var visited: Set<String> = []
    @ObservationIgnored private var remoteAt = Date.distantPast

    init(
        source: WorkSource, preferences: Preferences, clock: @escaping () -> Date = { .now }, calendar: Calendar = .autoupdatingCurrent
    ) {
        self.clock = clock
        self.calendar = calendar
        self.source = source
        self.preferences = preferences
    }

    func rootsChanged() async {
        generation += 1
        asking = nil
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
        groups = []
        agentRows = []
        serverRows = []
        visited = []
        hasLoaded = false
        hasReadAgents = false
        haveAgentsAnswered = false
        hasGitHubAnswered = false
        hasReadServers = false
        await refresh(everything: true)
    }

    func refresh(everything: Bool = false, now: Date = .now) async {
        if let current {
            if everything { wantsEverything = true }
            await current.value
            if wantsEverything {
                wantsEverything = false
                await refresh(everything: true)
            }
            return
        }
        turn += 1
        let mine = turn
        let task = Task {
            await load(everything: everything, now: now)
            guard mine == turn else { return }
            current = nil
            isRefreshing = false
        }
        current = task
        isRefreshing = true
        await task.value
    }

    func refreshActivity(thorough: Bool = true) async {
        let run = generation
        async let present = source.agents(near: Self.everywhere, thorough: thorough)
        let servers = await source.scan(inside: Self.everywhere)
        guard run == generation else { return }
        reading = servers
        hasReadServers = true
        rebuild()
        let answer = await present
        guard run == generation else { return }
        var agents = answer.agents
        if thorough || !answer.isComplete { haveAgentsAnswered = answer.isComplete }
        let known = Dictionary(self.agents.compactMap { agent in agent.session.map { ($0, agent.usage) } }) { $1 }
        for index in agents.indices { agents[index].usage = agents[index].session.flatMap { known[$0] ?? nil } }
        self.agents = agents
        hasReadAgents = true
        rebuild()
        guard thorough else { return watchAgents(answer) }
        await adoptRepositories(run)
        guard run == generation else { return }
        for index in agents.indices {
            if let session = agents[index].session { agents[index].usage = await source.usage(ofSession: session) }
        }
        guard run == generation else { return }
        self.agents = agents
        rebuild()
        watchAgents(answer)
    }

    private func watchAgents(_ answer: AgentReading) {
        if answer.isComplete { report(watch.agents(agentRows)) }
    }

    private func report(_ change: AlertWatch.Change) {
        let wanted = isPanelOpen ? [] : change.fresh.filter { preferences.alerts.contains($0.kind) }
        guard !wanted.isEmpty || !change.settled.isEmpty else { return }
        alert(AlertWatch.Change(fresh: wanted, settled: change.settled))
    }

    func restChecks() async {
        guard current == nil, hasLoaded, preferences.alerts.contains(.checks), isWaitingForChecks else { return }
        await refresh()
    }

    func finishWelcome() {
        preferences.hasSeenWelcome = true
        isWelcoming = false
    }

    func show(_ target: WorkAlert.Target) async {
        isWelcoming = false
        cancelClose()
        guard !find(target) else { return }
        await refresh()
        _ = find(target)
    }

    private func find(_ target: WorkAlert.Target) -> Bool {
        switch target {
        case .agent(let row):
            guard let found = agentRows.first(where: { $0.value.rowID == row }) else { return false }
            reveal(found.value)
        case .lane(let id):
            let lanes = groups.flatMap(\.items)
            let same = lanes.first { $0.id == id } ?? lanes.first { $0.id.repository == id.repository && $0.id.branch != nil && $0.id.branch == id.branch }
            guard let same else { return false }
            reveal(same)
        }
        return true
    }

    func tick(now: Date = .now) async {
        guard current == nil else { return }
        if now.timeIntervalSince(localAt) > 15 { return await refresh(now: now) }
        await refreshActivity()
    }

    func restAgents() async {
        guard current == nil, hasLoaded else { return }
        await refreshActivity(thorough: false)
    }

    private var folders: [String] { states.values.flatMap { $0.branches.compactMap { $0.worktree?.path } } }

    private var isWaitingForChecks: Bool { remote.values.contains { $0.values.contains { $0.checks == .running } } }

    private func load(everything: Bool, now: Date) async {
        let run = generation
        guard hasGit else {
            hasLoaded = true
            return
        }
        if everything || now.timeIntervalSince(discoveredAt) > 300 {
            let found = await source.repositories(in: preferences.search)
            guard run == generation else { return }
            preferences.known = found.map(\.id)
            repositories = found.filter { !preferences.hidden.contains($0.id) }
            visited = []
            discoveredAt = now
            denied = await source.deniedFolders(in: preferences.search)
            guard run == generation else { return }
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
        guard run == generation else { return }
        report(watch.checks(items, answered: Set(remote.keys.filter { problems[$0] == nil })))
        guard asking == nil else { return }
        asking = Set(calls.keys)
    }

    private func adoptRepositories(_ run: Int) async {
        let places = Set((agents.map(\.workingDirectory) + reading.servers.map(\.workingDirectory)).filter { owner(of: $0) == nil })
        let search = preferences.search
        for place in places.subtracting(visited).sorted() {
            visited.insert(place)
            guard let found = await source.repository(containing: place, in: search), run == generation else { continue }
            guard !repositories.contains(where: { $0.id == found.id }), !preferences.hidden.contains(found.id) else { continue }
            repositories.append(found)
            preferences.known = repositories.map(\.id) + preferences.known.filter(preferences.hidden.contains)
            guard let state = try? await source.state(of: found, in: search), run == generation else { continue }
            states[found.id] = state
            rebuild()
        }
    }

    private func loadStates(_ run: Int) async {
        let source = source
        let search = preferences.search
        var found: [String: RepositoryState] = [:]
        var failed: [Repository] = []
        await withTaskGroup(of: (Repository, RepositoryState?).self) { group in
            for repository in repositories {
                group.addTask { (repository, try? await source.state(of: repository, in: search)) }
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

    private var wantedBranches: [GitHubSlug: Set<String>] {
        var wanted: [GitHubSlug: Set<String>] = [:]
        for state in states.values {
            guard let slug = state.github else { continue }
            wanted[slug, default: []].formUnion(state.branches.filter { !$0.isDefault }.compactMap(\.name))
        }
        return wanted.filter { !$0.value.isEmpty }
    }

    private func loadRemote(_ run: Int) async {
        let wanted = wantedBranches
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
        let hidden = Set(preferences.known).intersection(preferences.hidden)
        let names = RepositoryNames.distinct(repositories + hidden.map(Repository.init(at:)))
        func named(_ repository: Repository) -> Repository {
            Repository(commonDirectory: repository.commonDirectory, name: names[repository.id] ?? repository.name)
        }
        let ordered = repositories.compactMap { repository in
            states[repository.id].map { state in
                var state = state
                state.repository = named(repository)
                return state
            }
        }
        var board = WorkList.groups(ordered, remote: remote, servers: reading.servers, agents: agents, now: clock())
        let fresh = WorkList.items(ordered, remote: remote, servers: reading.servers, agents: agents)
        if fresh != items { items = fresh }
        let byFolder = Dictionary(board.flatMap(\.items).compactMap { item in item.branch.worktree.map { ($0.path, item) } }) { $1 }
        board += unreadable.map { RepositoryGroup(repository: named($0), isReadable: false) }
        if board != groups { groups = board }
        let answered = wantedBranches.keys.allSatisfy { remote[$0] != nil && problems[$0] == nil }
        if answered != hasGitHubAnswered { hasGitHubAnswered = answered }
        fit(keeping: isPanelOpen ? fitting : [])
        func linked<Value>(_ value: Value, at directory: String) -> Linked<Value> {
            Linked(value: value, item: owner(of: directory).flatMap { byFolder[$0] })
        }
        let presences = agents.sorted { ($0.rank, $0.workingDirectory) < ($1.rank, $1.workingDirectory) }
            .map { linked($0, at: $0.workingDirectory) }
        if presences != agentRows { agentRows = presences }
        let open = ServerList.withoutHelpers(reading.servers).sorted { ($0.ports.first ?? 0) < ($1.ports.first ?? 0) }.map { linked($0, at: $0.workingDirectory) }
        let tied = open.filter { $0.item != nil } + open.filter { $0.item == nil }
        if tied != serverRows { serverRows = tied }
        announceCalls()
        if let stopRequest, !reading.servers.contains(where: { $0.identity == stopRequest }) { self.stopRequest = nil }
    }

    private var calls: [String: String] {
        let lanes = attention.map { item in
            ("\(item.id) \(item.nextStep.isAgentWaiting)", "\(StepText.title(item)), \(item.repository.name): \(StepText.sentence(item))")
        }
        let loose = looseWaiting.map { ($0.rowID, "\(($0.workingDirectory as NSString).lastPathComponent): \(StepText.presence($0))") }
        return Dictionary(lanes + loose) { first, _ in first }
    }

    private func announceCalls() {
        guard let known = asking else { return }
        let calls = calls
        asking = Set(calls.keys)
        let fresh = calls.filter { !known.contains($0.key) }.map(\.value)
        if fresh.count == 1 { announce(fresh[0]) } else if !fresh.isEmpty { announce(StepText.attention(self)) }
    }

    func open(_ agent: AgentPresence) async {
        notice = nil
        guard await !source.open(agent) else { return }
        notice = .agentNotFound(agent.kind.name)
        await refreshActivity()
    }

    private func fit(keeping kept: Set<Repository.ID>) {
        let now = clock()
        let fresh = kept.union(groups.filter { $0.fits(preferences.period, now: now, calendar: calendar) }.map(\.id))
        if fresh != fitting { fitting = fresh }
    }

    func isOpen(_ group: RepositoryGroup) -> Bool { openChoices[group.id] ?? (!group.current.isEmpty && fitting.contains(group.id)) }

    func toggleOthers() {
        showsOthers.toggle()
        if showsOthers { revealed = others.first.map { AnyHashable($0.id) } }
    }

    func toggle(_ group: RepositoryGroup) { openChoices[group.id] = !isOpen(group) }

    func showsInactive(_ group: RepositoryGroup) -> Bool { openChoices[Self.inactiveID(group)] ?? false }

    func toggleInactive(_ group: RepositoryGroup) { openChoices[Self.inactiveID(group)] = !showsInactive(group) }

    static func inactiveID(_ group: RepositoryGroup) -> String { "inactive " + group.id }

    func toggle(_ item: WorkItem) {
        stopRequest = nil
        expanded = expanded == item.id ? nil : item.id
    }

    func toggle(_ agent: AgentPresence) { expandedAgent = expandedAgent == agent.rowID ? nil : agent.rowID }

    func toggle(_ server: LocalServer) {
        stopRequest = nil
        expandedServer = expandedServer == server.identity ? nil : server.identity
    }

    func reveal(_ item: WorkItem) {
        if let group = groups.first(where: { $0.id == item.repository.id }), !group.attention.contains(where: { $0.id == item.id }) {
            if !isOpen(group) { toggle(group) }
            if group.inactive.contains(where: { $0.id == item.id }), !showsInactive(group) { toggleInactive(group) }
        }
        if !fitting.contains(item.repository.id) { showsOthers = true }
        tab = .repositories
        expanded = item.id
        revealed = item.id
    }

    func reveal(_ agent: AgentPresence) {
        tab = .agents
        expandedAgent = agent.rowID
        revealed = agent.rowID
    }

    func finishReveal() { revealed = nil }

    func revealAttention() {
        tab = .repositories
        revealed = waiting.first.map { AnyHashable($0.id) } ?? looseWaiting.first.map { AnyHashable($0.rowID) } ?? blocked.first.map { AnyHashable($0.id) }
    }

    func hide(_ repository: Repository) async {
        preferences.hide(repository)
        repositories.removeAll { $0.id == repository.id }
        unreadable.removeAll { $0.id == repository.id }
        states[repository.id] = nil
        rebuild()
    }

    func includePersonalFolders(_ isIncluded: Bool) async {
        preferences.includesPersonalFolders = isIncluded
        await rootsChanged()
    }

    func panelOpened() {
        fit(keeping: [])
        isPanelOpen = true
    }

    func panelClosed() {
        isPanelOpen = false
        showsOthers = false
        fit(keeping: [])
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
        reviewTurn += 1
        let mine = reviewTurn
        let request = await makeRequest(for: item, wasUpdated: wasUpdated)
        guard mine == reviewTurn, page != .list else { return }
        page = .close(request)
    }

    private func makeRequest(for item: WorkItem, wasUpdated: Bool = false) async -> CloseRequest {
        var review = await source.reviewClose(of: item)
        let path = item.branch.worktree?.path ?? ""
        async let present = source.agents(near: Self.everywhere, thorough: true)
        let reading = await source.scan(inside: Self.everywhere)
        let agents = await present.agents
        var fresh = item
        fresh.servers = reading.servers.filter { owner(of: $0.workingDirectory) == path }
        fresh.agents = agents.filter { owner(of: $0.workingDirectory) == path }
        for kind in AgentKind.allCases where fresh.agents.contains(where: { $0.kind == kind }) { review.blockers.append(.agentInUse(kind)) }
        let tools = reading.tools.filter { owner(of: $0.workingDirectory) == path }
        let above = agents.filter { $0.workingDirectory != path && WorkList.contains(path, in: $0.workingDirectory) }
        return CloseRequest(item: fresh, review: review, tools: tools, agentsAbove: above, wasUpdated: wasUpdated)
    }

    private static let everywhere = ["/"]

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
