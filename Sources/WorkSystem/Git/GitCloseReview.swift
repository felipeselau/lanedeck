import Foundation
import WorkCore

extension GitReader {
    public func reviewClose(of item: WorkItem) async -> CloseReview {
        await measured(await inspect(item))
    }

    func inspect(_ item: WorkItem) async -> CloseReview {
        var review = CloseReview(
            path: item.branch.worktree?.path ?? "", branch: item.branch.name, head: item.branch.head, blockers: [], ignored: []
        )
        guard let expected = item.branch.worktree else {
            review.blockers = [.noWorktree]
            return review
        }
        do {
            let snapshot = try await GitSnapshot.read(item.repository, with: runner)
            guard let entry = snapshot.worktrees.first(where: { $0.path == expected.path }) else {
                throw GitProblem.unreadable("worktree")
            }
            if entry.isMain || expected.isMain { review.blockers.append(.mainWorktree) }
            if entry.isLocked { review.blockers.append(.locked) }
            guard isPresent(entry, in: item.repository), !entry.head.isEmpty else { throw GitProblem.unreadable("worktree") }
            review.branch = entry.branch
            review.head = entry.head
            if entry.branch == nil { review.blockers.append(.detached) }
            if entry.branch != item.branch.name { review.blockers.append(.changedOnDisk) }
            if try operation(at: entry.path) != nil { review.blockers.append(.operationInProgress) }
            review.blockers += try await historyBlockers(entry, item, snapshot)
            try await inspectFiles(of: entry, among: snapshot.worktrees, into: &review)
        } catch {
            if !review.blockers.contains(.changedOnDisk) { review.blockers.append(.changedOnDisk) }
        }
        return review
    }

    func measured(_ review: CloseReview) async -> CloseReview {
        await DiskPath.offCooperativePool {
            var review = review
            let deadline = Date().addingTimeInterval(8)
            for index in review.ignored.indices {
                review.ignored[index].bytes = FolderWalk.size(
                    of: review.path + "/" + review.ignored[index].path, deadline: deadline
                )
            }
            return review
        }
    }

    private func historyBlockers(
        _ entry: WorktreeEntry, _ item: WorkItem, _ snapshot: GitSnapshot
    ) async throws -> [CloseBlocker] {
        guard snapshot.hasRemote else { return [.noRemote, .notIntegrated] }
        let history = history(of: item.repository, snapshot, cache: PatchCache())
        guard let name = entry.branch else {
            let count = try await history.commitsOnNoRemote(entry.head)
            return count > 0 ? [.unpushed(count)] : []
        }
        guard let branch = snapshot.local(name), branch.head == entry.head else { throw GitProblem.unreadable("branch") }
        if hasMergeProof(item, branch, snapshot) { return [] }
        var blockers: [CloseBlocker] = []
        if try await history.integrations(of: [branch])[branch.fullName] != .integrated { blockers.append(.notIntegrated) }
        let count = try await history.unpushed(branch)
        if count > 0 { blockers.append(.unpushed(count)) }
        return blockers
    }

    private func hasMergeProof(_ item: WorkItem, _ branch: GitRef, _ snapshot: GitSnapshot) -> Bool {
        guard let request = item.remote?.pullRequest, snapshot.remoteDefault != nil, item.branch.name == branch.name,
              item.github == snapshot.github, branch.name != snapshot.defaultBranch else { return false }
        return request.state == .merged && request.base == snapshot.defaultBranch && request.head == branch.head
    }

    private func inspectFiles(
        of entry: WorktreeEntry, among worktrees: [WorktreeEntry], into review: inout CloseReview
    ) async throws {
        let index = try IndexEntry.parse(try await runner.read(["ls-files", "-v", "-s", "-z"], in: entry.path))
        let hidden = try await HiddenChanges(runner: runner, folder: entry.path).count(in: index)
        let inside = worktrees.map(\.path).filter { $0.hasPrefix(entry.path + "/") && DiskPath.exists($0) }
        let submodules = index.filter { $0.mode == "160000" }.map { entry.path + "/" + $0.path }
            .filter { DiskPath.exists($0 + "/.git") }
        let path = entry.path
        let nested = try await DiskPath.offCooperativePool { Result { try FolderWalk.nestedRepositories(in: path) } }.get()
        let fixed = try await DiskPath.offCooperativePool { Result { try FolderWalk.unremovable(in: path) } }.get()
        if let fixed { review.blockers.append(.unremovable(fixed)) }

        let status = try StatusReading.parse(try await runner.read(
            [
                "status", "--porcelain=v2", "-z", "--untracked-files=all", "--ignored=matching",
                "--ignore-submodules=none",
            ],
            in: entry.path
        ))
        let uncommitted = status.changed.count + status.conflicted.count
        if uncommitted > 0 { review.blockers.append(.uncommitted(uncommitted)) }
        if !status.untracked.isEmpty { review.blockers.append(.untracked(status.untracked.count)) }
        if hidden > 0 { review.blockers.append(.hiddenChanges(hidden)) }
        review.blockers += Set(inside + submodules + nested).sorted().map { .nestedRepository($0) }
        review.ignored = status.ignored.sorted().map { name in
            let isDirectory = name.hasSuffix("/")
            let path = isDirectory ? String(name.dropLast()) : name
            return IgnoredEntry(path: path, isDirectory: isDirectory, recipe: isDirectory ? Recipe.proof(for: path, in: entry.path) : nil)
        }
        let large = try await runner.read(["ls-files", "-z", "--", ":(attr:filter=lfs)"], in: entry.path).fields.count
        if large > 0 { review.limits.append(.largeFiles(large)) }
        let modules = index.count { $0.mode == "160000" }
        if modules > 0 { review.limits.append(.submodules(modules)) }
        if let folder = GitFolder.directory(of: entry.path), ["config.worktree", "info/sparse-checkout"].contains(where: { DiskPath.exists(folder + "/" + $0) }) {
            review.limits.append(.folderSettings)
        }
    }
}
