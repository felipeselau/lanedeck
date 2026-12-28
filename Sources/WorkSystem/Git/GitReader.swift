import Foundation
import WorkCore

public struct GitReader: Sendable {
    let runner: GitRunner
    let patches = PatchCache()
    let counts = AnswerCache<Int>()

    public init?(git: URL? = nil) { self.init(git: git, inherited: [:]) }

    init?(git: URL?, inherited: [String: String]) {
        guard let found = git ?? GitLocator.find(), GitLocator.isExecutable(found) else { return nil }
        runner = GitRunner(git: found, inherited: inherited)
    }

    public func repositories(in roots: [URL]) async -> [Repository] {
        let paths = roots.map(\.path)
        return await DiskPath.offCooperativePool { GitSearch.repositories(in: paths) }
    }

    public func state(of repository: Repository, in search: RepositorySearch? = nil) async throws -> RepositoryState {
        let snapshot = try await GitSnapshot.read(repository, with: runner)
        let history = history(of: repository, snapshot)
        let entries = snapshot.worktrees.filter { entry in
            (search?.allows(DiskPath.resolved(entry.path) ?? entry.path) ?? true) && isPresent(entry, in: repository)
        }
        let folders = try await withThrowingTaskGroup(of: (Int, WorktreeState?).self) { group in
            for (index, entry) in entries.enumerated() {
                group.addTask { (index, try await worktreeState(entry, in: repository)) }
            }
            return try await group.reduce(into: [Int: WorktreeState]()) { $0[$1.0] = $1.1 }
        }

        let open = Set(entries.compactMap(\.branch))
        let recent = Date().addingTimeInterval(-30 * 24 * 60 * 60)
        let loose = snapshot.locals.filter { !open.contains($0.name) && $0.name != snapshot.defaultBranch }
        let listed = snapshot.locals.filter { open.contains($0.name) } + loose.filter { $0.date >= recent }
            + (try await history.withLocalCommits(among: loose.filter { $0.date < recent }))
        let forgotten = try await merged(among: loose.filter { branch in !listed.contains { $0.name == branch.name } }, snapshot, repository)
        let integrations = try await history.integrations(of: listed + forgotten)
        let shown = listed.filter { open.contains($0.name) || integrations[$0.fullName] != .integrated }
        let unpushed = try await withThrowingTaskGroup(of: (String, Int).self) { group in
            for branch in shown { group.addTask { (branch.fullName, try await history.unpushed(branch)) } }
            return try await group.reduce(into: [String: Int]()) { $0[$1.0] = $1.1 }
        }

        func state(_ branch: GitRef, _ folder: WorktreeState?) -> BranchState {
            BranchState(
                name: branch.name, head: branch.head, lastCommit: branch.date, lastSubject: branch.subject,
                isDefault: branch.name == snapshot.defaultBranch, hasRemoteBranch: snapshot.hasRemoteBranch(branch),
                unpushed: unpushed[branch.fullName] ?? 0,
                behind: snapshot.remoteBranches[branch.upstream] == nil ? 0 : branch.behind,
                integration: integrations[branch.fullName] ?? .open, worktree: folder,
                lastMove: GitMoves.last(in: repository.commonDirectory + "/logs/" + branch.fullName)
            )
        }

        var branches: [BranchState] = []
        for (index, entry) in entries.enumerated() {
            guard let folder = folders[index] else { continue }
            if let name = entry.branch, let branch = snapshot.local(name) {
                branches.append(state(branch, folder))
            } else if let name = entry.branch {
                branches.append(BranchState(
                    name: name, head: "", lastCommit: .distantPast, isDefault: name == snapshot.defaultBranch,
                    hasRemoteBranch: false, worktree: folder
                ))
            } else {
                branches.append(try await detached(entry, folder, history))
            }
        }
        branches += shown.filter { !open.contains($0.name) }.map { state($0, nil) }
        let merged = (listed + forgotten).filter {
            !open.contains($0.name) && integrations[$0.fullName] == .integrated && $0.target.isEmpty && !isInUse($0.name, in: snapshot)
        }
        return RepositoryState(
            repository: repository, defaultBranch: snapshot.defaultBranch, hasRemote: snapshot.hasRemote,
            github: snapshot.github, branches: branches, merged: merged.map { state($0, nil) }
        )
    }

    private func merged(among branches: [GitRef], _ snapshot: GitSnapshot, _ repository: Repository) async throws -> [GitRef] {
        guard !branches.isEmpty, let base = snapshot.remoteDefault else { return [] }
        let names = Set(try await runner.read(
            ["for-each-ref", "--format=%(refname)", "--merged=" + base.head, "refs/heads"], in: repository.commonDirectory
        ).lines)
        return Array(branches.filter { names.contains($0.fullName) }.sorted { $0.date > $1.date }.prefix(100))
    }

    func history(of repository: Repository, _ snapshot: GitSnapshot, cache: PatchCache? = nil) -> GitHistory {
        GitHistory(runner: runner, directory: repository.commonDirectory, snapshot: snapshot, cache: cache ?? patches, counts: cache == nil ? counts : AnswerCache())
    }

    func isPresent(_ entry: WorktreeEntry, in repository: Repository) -> Bool {
        guard !entry.isBare, !entry.isPrunable, DiskPath.isRealDirectory(entry.path),
              let directory = GitFolder.directory(of: entry.path) else { return false }
        return GitFolder.common(of: directory) == repository.commonDirectory
    }

    func operation(at path: String) throws -> WorktreeState.Operation? {
        guard let directory = GitFolder.directory(of: path) else { throw GitProblem.unreadable("worktree") }
        switch GitFolder.operation(in: directory) {
        case nil: return nil
        case "MERGE_HEAD": return .merge
        case "CHERRY_PICK_HEAD": return .cherryPick
        case "REVERT_HEAD": return .revert
        case "BISECT_LOG": return .bisect
        case "sequencer/todo":
            return DiskPath.firstLine(directory + "/sequencer/todo")?.hasPrefix("revert") == true ? .revert : .cherryPick
        default: return .rebase
        }
    }

    private func worktreeState(_ entry: WorktreeEntry, in repository: Repository) async throws -> WorktreeState? {
        do {
            let status = try StatusReading.parse(try await runner.read(
                ["status", "--porcelain=v2", "-z", "--untracked-files=all", "--ignore-submodules=none"], in: entry.path
            ))
            let touched = (status.conflicted + status.changed + status.untracked).prefix(200)
            return WorktreeState(
                path: entry.path, isMain: entry.isMain, isLocked: entry.isLocked, changed: status.changed.count,
                untracked: status.untracked.count, conflicted: status.conflicted.count,
                operation: try operation(at: entry.path),
                lastEdit: touched.compactMap { DiskPath.modified(entry.path + "/" + $0) }.max(),
                lastMove: GitFolder.directory(of: entry.path).flatMap { GitMoves.last(in: $0 + "/logs/HEAD") }
            )
        } catch {
            if isPresent(entry, in: repository) { throw error }
            return nil
        }
    }

    private func detached(_ entry: WorktreeEntry, _ folder: WorktreeState, _ history: GitHistory) async throws -> BranchState {
        let fields = try await runner.read(
            ["log", "-1", "-z", "--no-show-signature", "--no-patch", "--format=%ct%x00%s", entry.head, "--"],
            in: history.directory
        ).fields
        guard fields.count >= 1, let seconds = TimeInterval(fields[0]) else { throw GitProblem.unreadable("log") }
        return BranchState(
            name: nil, head: entry.head, lastCommit: Date(timeIntervalSince1970: seconds),
            lastSubject: fields.count > 1 ? fields[1] : "", hasRemoteBranch: false,
            unpushed: try await history.commitsOnNoRemote(entry.head), worktree: folder
        )
    }
}
