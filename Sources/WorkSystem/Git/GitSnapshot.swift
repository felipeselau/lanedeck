import Foundation
import WorkCore

struct GitSnapshot: Sendable {
    private static let usualDefaults = ["main", "master", "trunk", "develop"]

    var worktrees: [WorktreeEntry]
    var hasRemote: Bool
    var github: GitHubSlug?
    var defaultBranch: String?
    var remoteDefault: GitRef?
    var locals: [GitRef]
    var remoteBranches: [String: GitRef]
    var remoteName: String?
    var remoteKey = 0

    static func read(_ repository: Repository, with runner: GitRunner) async throws -> GitSnapshot {
        let directory = repository.commonDirectory
        async let worktreeOutput = runner.read(["worktree", "list", "--porcelain", "-z"], in: directory)
        async let remoteOutput = runner.read(["remote", "-v"], in: directory)
        async let refOutput = runner.read(["for-each-ref", GitRef.format, "refs/heads", "refs/remotes"], in: directory)

        let worktrees = WorktreeEntry.parse(try await worktreeOutput)
        let remotes = GitRemote.parse(try await remoteOutput)
        let refs = GitRef.parse(try await refOutput)
        let remote = GitRemote.preferred(remotes)
        let locals = refs.filter { $0.fullName.hasPrefix(GitRef.heads) }
        let remoteBranches = Dictionary(
            refs.filter { $0.fullName.hasPrefix(GitRef.remotes) && $0.target.isEmpty }.map { ($0.fullName, $0) },
            uniquingKeysWith: { first, _ in first }
        )

        var remoteDefault: GitRef?
        var defaultBranch: String?
        if let remote {
            let prefix = GitRef.remotes + remote.name + "/"
            let pointer = refs.first { $0.fullName == prefix + "HEAD" }?.target ?? ""
            remoteDefault = remoteBranches[pointer] ?? usualDefaults.lazy.compactMap { remoteBranches[prefix + $0] }.first
            defaultBranch = remoteDefault.map { String($0.fullName.dropFirst(prefix.count)) }
        }
        if defaultBranch == nil {
            let names = Set(locals.map(\.name)).union(worktrees.compactMap(\.branch))
            defaultBranch = usualDefaults.first(where: names.contains)
        }
        return GitSnapshot(
            worktrees: worktrees, hasRemote: !remotes.isEmpty, github: remote?.github, defaultBranch: defaultBranch,
            remoteDefault: remoteDefault, locals: locals, remoteBranches: remoteBranches, remoteName: remote?.name,
            remoteKey: Set(remoteBranches.values.map(\.head)).hashValue
        )
    }

    func local(_ name: String) -> GitRef? { locals.first { $0.name == name } }

    func hasRemoteBranch(_ branch: GitRef) -> Bool {
        if let remoteName, remoteBranches[GitRef.remotes + remoteName + "/" + branch.name] != nil { return true }
        guard remoteBranches[branch.upstream] != nil else { return false }
        return branch.upstream != remoteDefault?.fullName || branch.name == defaultBranch
    }
}
