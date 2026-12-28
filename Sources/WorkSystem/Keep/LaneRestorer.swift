import Foundation
import WorkCore

public struct LaneRestorer: Sendable {
    private let reader: GitReader
    private let store: LaneStore

    public init(reader: GitReader, store: LaneStore) {
        self.reader = reader
        self.store = store
    }

    public func review(_ lane: KeptLane) async -> Result<RestorePlan, RestoreProblem> {
        do { return .success(try await plan(lane)) } catch { return .failure(Self.problem(error)) }
    }

    public func restore(_ id: UUID, confirmed plan: RestorePlan) async -> RestoreProblem? {
        do {
            let lock = try store.lock()
            defer { lock.release() }
            guard var lane = store.record(id) else { throw RestoreProblem.copyIncomplete }
            guard try await self.plan(lane) == plan else { throw RestoreProblem.changed }
            let known = try await intact(lane)
            let before = lane.state
            lane.state = .restoring
            try store.save(lane)
            try store.pause(.restoring)
            if !plan.isContinuing {
                do { try await add(lane, recreating: plan.recreatesBranch) } catch {
                    lane.state = before
                    try? store.save(lane)
                    throw error
                }
            }
            try store.pause(.added)
            try await keeper.bringSettings(lane)
            if lane.hasFolder { try await fill(lane, with: known) }
            try store.pause(.filled)
            lane.state = .restored
            try store.save(lane)
            return nil
        } catch { return Self.problem(error) }
    }

    private var keeper: BranchKeeper { BranchKeeper(reader: reader, store: store) }

    private func plan(_ lane: KeptLane) async throws -> RestorePlan {
        guard lane.isComplete else { throw RestoreProblem.copyIncomplete }
        guard GitFolder.isStore(lane.repository.commonDirectory) else { throw RestoreProblem.repositoryMissing }
        let snapshot = try await GitSnapshot.read(lane.repository, with: reader.runner)
        guard lane.hasFolder else {
            guard let branch = snapshot.local(lane.branch) else {
                guard try await keeper.hasCommits(lane) else { throw RestoreProblem.commitMissing }
                return RestorePlan(recreatesBranch: true)
            }
            guard branch.head == lane.head else { throw RestoreProblem.branchMoved }
            return RestorePlan(isContinuing: true)
        }
        let there = snapshot.worktrees.first { $0.path == lane.path }
        if lane.state == .restoring, let there, there.branch == lane.branch, there.head == lane.head, !there.isLocked, !there.isPrunable,
           reader.isPresent(there, in: lane.repository), try await isCheckedOut(there) {
            return RestorePlan(isContinuing: true)
        }
        if let holder = snapshot.worktrees.first(where: { $0.branch == lane.branch && $0.path != lane.path }) {
            throw RestoreProblem.branchInUse(holder.path)
        }
        guard isFree(lane.path), there == nil || there.map({ isLeftover($0, of: lane) }) == true else { throw RestoreProblem.pathTaken }
        guard let branch = snapshot.local(lane.branch) else {
            guard try await keeper.hasCommits(lane) else { throw RestoreProblem.commitMissing }
            return RestorePlan(recreatesBranch: true)
        }
        guard branch.head == lane.head else { throw RestoreProblem.branchMoved }
        return RestorePlan()
    }

    private func isLeftover(_ entry: WorktreeEntry, of lane: KeptLane) -> Bool {
        entry.branch == lane.branch && entry.head == lane.head && entry.isPrunable && !entry.isLocked && !entry.isMain && !DiskPath.exists(lane.path)
    }

    private func isCheckedOut(_ entry: WorktreeEntry) async throws -> Bool {
        let status = try StatusReading.parse(try await reader.runner.read(
            ["status", "--porcelain=v2", "-z", "--untracked-files=no", "--ignore-submodules=all"], in: entry.path
        ))
        return status.changed.isEmpty && status.conflicted.isEmpty
    }

    private func isFree(_ path: String) -> Bool {
        let parent = DiskPath.parent(of: path)
        if DiskPath.exists(parent), DiskPath.resolved(parent) != parent { return false }
        guard DiskPath.exists(path) else { return true }
        guard DiskPath.isRealDirectory(path), let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return names.isEmpty
    }

    private func intact(_ lane: KeptLane) async throws -> FileTree {
        let store = store
        return try await DiskPath.offCooperativePool {
            Result {
                guard let known = store.tree(of: lane.id), let found = try? FileTree.read(lane.kept.map(\.path), in: store.files(lane.id)),
                      found.entries == known.entries else { throw RestoreProblem.copyDamaged }
                return known
            }
        }.get()
    }

    private func add(_ lane: KeptLane, recreating: Bool) async throws {
        if recreating { try await keeper.bringCommits(lane) }
        guard lane.hasFolder else { return try await keeper.makeBranch(lane) }
        let listed = try await GitSnapshot.read(lane.repository, with: reader.runner).worktrees
        if listed.contains(where: { $0.path == lane.path && isLeftover($0, of: lane) }) {
            _ = try await reader.runner.read(["worktree", "remove", lane.path], in: lane.repository.commonDirectory)
        }
        let target = recreating ? ["--no-track", "-b", lane.branch, lane.path, lane.head] : [lane.path, lane.branch]
        let result = try await reader.runner.run(
            ["worktree", "add"] + target, in: lane.repository.commonDirectory, timeout: 900,
            settings: ["filter.lfs.process=", "filter.lfs.smudge=", "filter.lfs.required=false"]
        )
        guard result.succeeded else {
            throw RestoreProblem.other(result.errorText.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        let snapshot = try await GitSnapshot.read(lane.repository, with: reader.runner)
        guard let made = snapshot.worktrees.first(where: { $0.path == lane.path }), made.branch == lane.branch, made.head == lane.head else {
            throw RestoreProblem.changed
        }
    }

    private func fill(_ lane: KeptLane, with known: FileTree) async throws {
        let source = store.files(lane.id)
        try await DiskPath.offCooperativePool {
            Result {
                let taken = try FileCopy.copy(known.entries, from: source, to: lane.path, through: ".restoring-" + lane.id.uuidString)
                let expected = Dictionary(uniqueKeysWithValues: known.own.map { ($0.path, $0) })
                let found = try FileTree.read(lane.kept.map(\.path), in: lane.path)
                let same = Set(found.own.filter { expected[$0.path] == $0 }.map(\.path))
                let wrong = Set(expected.keys).subtracting(same).union(taken.filter { !same.contains($0) })
                guard wrong.isEmpty else { throw RestoreProblem.filesInTheWay(wrong.sorted()) }
            }
        }.get()
    }

    private static func problem(_ error: any Error) -> RestoreProblem {
        if let problem = error as? RestoreProblem { return problem }
        switch LaneStore.problem(error) {
        case .busy: return .busy
        case .noSpace: return .other(String(cString: strerror(ENOSPC)))
        case .unreadable(let path): return .filesInTheWay([path])
        case .changed: return .copyDamaged
        case .other(let text): return .other(text)
        }
    }
}
