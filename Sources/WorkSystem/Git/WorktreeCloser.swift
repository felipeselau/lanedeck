import Foundation
import WorkCore

public struct WorktreeCloser: Sendable {
    private let reader: GitReader
    private let store: LaneStore

    public init(reader: GitReader, store: LaneStore) {
        self.reader = reader
        self.store = store
    }

    public enum Outcome: Equatable, Sendable {
        case closed
        case refused(CloseReview)
        case notKept(KeepProblem)
        case interrupted
        case failed(String)
    }

    public func close(_ item: WorkItem, confirmed review: CloseReview) async -> Outcome {
        let fresh = await reader.inspect(item)
        guard fresh.isAllowed, Self.withoutSizes(fresh) == Self.withoutSizes(review), let branch = fresh.branch else {
            return .refused(await reader.measured(fresh))
        }
        var lane = KeptLane(
            state: .copying, repository: item.repository, path: fresh.path, branch: branch, head: fresh.head, date: store.now(),
            kept: fresh.kept, left: fresh.left, limits: fresh.limits
        )
        do {
            let lock = try store.lock()
            defer { lock.release() }
            do {
                let original = try await keep(&lane)
                guard Self.withoutSizes(await reader.inspect(item)) == Self.withoutSizes(fresh) else { throw KeepProblem.changed }
                try store.pause(.reviewed)
                guard try await read(lane, at: lane.path) == original else { throw KeepProblem.changed }
            } catch is Interruption {
                throw Interruption()
            } catch {
                try? store.remove(lane.id)
                throw error
            }
            return await remove(&lane)
        } catch {
            return .notKept(LaneStore.problem(error))
        }
    }

    private func keep(_ lane: inout KeptLane) async throws -> FileTree {
        try store.open(lane)
        try store.pause(.copying)
        let original = try await read(lane, at: lane.path)
        let target = store.files(lane.id)
        let source = lane.path
        let taken = try await DiskPath.offCooperativePool { Result { try FileCopy.copy(original.entries, from: source, to: target) } }.get()
        guard taken.isEmpty else { throw KeepProblem.changed }
        try store.pause(.copied)
        guard try await read(lane, at: target).entries == original.entries else { throw KeepProblem.changed }
        try store.save(original, of: lane.id)
        lane.bytes = original.bytes
        lane.isComplete = true
        lane.state = .prepared
        sync_volume_np(store.root, SYNC_VOLUME_FULLSYNC | SYNC_VOLUME_WAIT)
        try store.save(lane)
        try store.pause(.prepared)
        return original
    }

    private func read(_ lane: KeptLane, at root: String) async throws -> FileTree {
        let tops = lane.kept.map(\.path)
        return try await DiskPath.offCooperativePool { Result { try FileTree.read(tops, in: root) } }.get()
    }

    private func remove(_ lane: inout KeptLane) async -> Outcome {
        let result = try? await reader.runner.run(["worktree", "remove", lane.path], in: lane.repository.commonDirectory, timeout: 900)
        if (try? store.pause(.removed)) == nil { return .interrupted }
        if result?.succeeded == true {
            lane.state = .closed
            try? store.save(lane)
            return .closed
        }
        if store.isIntact(lane) {
            try? store.remove(lane.id)
            let message = result?.errorText.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .failed(message.isEmpty ? "git worktree remove" : message)
        }
        lane.state = DiskPath.exists(lane.path) ? .interrupted : .closed
        try? store.save(lane)
        return .interrupted
    }

    private static func withoutSizes(_ review: CloseReview) -> CloseReview {
        var review = review
        for index in review.ignored.indices { review.ignored[index].bytes = nil }
        return review
    }
}
