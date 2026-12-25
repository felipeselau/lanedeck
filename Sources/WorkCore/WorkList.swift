import Foundation

public enum WorkList {
    public static func items(
        _ states: [RepositoryState], remote: [GitHubSlug: [String: RemoteBranch]], servers: [LocalServer]
    ) -> [WorkItem] {
        let folders = states.flatMap { $0.branches.compactMap { $0.worktree?.path } }.sorted { $0.count > $1.count }
        var owned: [String: [LocalServer]] = [:]
        for server in servers {
            guard let folder = folders.first(where: { contains(server.workingDirectory, in: $0) }) else { continue }
            owned[folder, default: []].append(server)
        }
        let items = states.flatMap { state in
            state.branches.map { branch in
                WorkItem(
                    repository: state.repository, github: state.github, defaultBranch: state.defaultBranch,
                    hasRemote: state.hasRemote, branch: branch,
                    remote: state.github.flatMap { slug in branch.name.flatMap { remote[slug]?[$0] } },
                    servers: branch.worktree.flatMap { owned[$0.path] } ?? []
                )
            }
        }
        return items.filter(isInProgress).sorted(by: precedes)
    }

    public static func contains(_ path: String, in folder: String) -> Bool {
        path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/")
    }

    private static func isInProgress(_ item: WorkItem) -> Bool {
        if !item.servers.isEmpty { return true }
        if item.branch.worktree == nil { return !item.isIntegrated }
        return !(item.branch.isDefault && item.nextStep == .nothing)
    }

    private static func precedes(_ left: WorkItem, _ right: WorkItem) -> Bool {
        if left.section != right.section { return left.section < right.section }
        if left.lastActivity != right.lastActivity { return left.lastActivity > right.lastActivity }
        return (left.repository.id, left.branch.name ?? "") < (right.repository.id, right.branch.name ?? "")
    }
}
