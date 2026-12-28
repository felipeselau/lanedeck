import Foundation

public enum WorkList {
    public static func items(
        _ states: [RepositoryState], remote: [GitHubSlug: [String: RemoteBranch]], servers: [LocalServer],
        agents: [AgentPresence] = []
    ) -> [WorkItem] {
        groups(states, remote: remote, servers: servers, agents: agents).flatMap(\.items).filter(isInProgress).sorted(by: precedes)
    }

    public static func groups(
        _ states: [RepositoryState], remote: [GitHubSlug: [String: RemoteBranch]], servers: [LocalServer],
        agents: [AgentPresence] = [], now: Date = .now
    ) -> [RepositoryGroup] {
        let folders = states.flatMap { $0.branches.compactMap { $0.worktree?.path } }.sorted { $0.count > $1.count }
        func grouped<Value>(_ values: [Value], by directory: (Value) -> String) -> [String: [Value]] {
            var owned: [String: [Value]] = [:]
            for value in values {
                guard let folder = folders.first(where: { contains(directory(value), in: $0) }) else { continue }
                owned[folder, default: []].append(value)
            }
            return owned
        }
        let owned = grouped(servers, by: \.workingDirectory)
        let present = grouped(agents.sorted { $0.rank < $1.rank }, by: \.workingDirectory)
        return states.map { state in
            func item(_ branch: BranchState) -> WorkItem {
                WorkItem(
                    repository: state.repository, github: state.github, defaultBranch: state.defaultBranch,
                    hasRemote: state.hasRemote, branch: branch,
                    remote: state.github.flatMap { slug in branch.name.flatMap { remote[slug]?[$0] } },
                    servers: branch.worktree.flatMap { owned[$0.path] } ?? [],
                    agents: branch.worktree.flatMap { present[$0.path] } ?? []
                )
            }
            let items = state.branches.map(item).sorted(by: precedes)
            return RepositoryGroup(
                repository: state.repository, attention: items.filter { $0.section == .attention },
                current: items.filter { isInProgress($0) && $0.section != .attention && !$0.isInactive(at: now) },
                quiet: items.filter { isQuiet($0) && !$0.isInactive(at: now) },
                inactive: items.filter { (isInProgress($0) || isQuiet($0)) && $0.isInactive(at: now) },
                ready: (items + state.merged.map(item)).filter(\.isReadyToClean), lastActivity: items.map(\.lastActivity).max() ?? .distantPast
            )
        }.sorted(by: RepositoryGroup.precedes)
    }

    public static func contains(_ path: String, in folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    private static func isQuiet(_ item: WorkItem) -> Bool { !isInProgress(item) && item.branch.worktree != nil }

    private static func isInProgress(_ item: WorkItem) -> Bool {
        if item.section == .attention || !item.servers.isEmpty || !item.agents.isEmpty { return true }
        if item.branch.worktree == nil { return !item.isIntegrated }
        guard item.branch.isDefault else { return true }
        switch item.nextStep {
        case .nothing, .pull: return false
        default: return true
        }
    }

    private static func precedes(_ left: WorkItem, _ right: WorkItem) -> Bool {
        if left.section != right.section { return left.section < right.section }
        if left.nextStep.isAgentWaiting != right.nextStep.isAgentWaiting { return left.nextStep.isAgentWaiting }
        if left.lastActivity != right.lastActivity { return left.lastActivity > right.lastActivity }
        return (left.repository.id, left.branch.name ?? "") < (right.repository.id, right.branch.name ?? "")
    }
}
