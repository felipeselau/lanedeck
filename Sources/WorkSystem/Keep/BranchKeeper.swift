import CryptoKit
import Foundation
import WorkCore

struct BranchKeeper: Sendable {
    static let bundleName = "/branch.bundle"

    let reader: GitReader
    let store: LaneStore

    func save(_ lane: inout KeptLane) async throws {
        let directory = lane.repository.commonDirectory
        lane.upstream = try await settings(of: lane.branch, in: directory)
        let snapshot = try await GitSnapshot.read(lane.repository, with: reader.runner)
        guard let base = snapshot.remoteDefault, snapshot.local(lane.branch)?.head == lane.head else { throw KeepProblem.changed }
        let inside = try await reader.runner.run(["merge-base", "--is-ancestor", lane.head, base.head], in: directory)
        if inside.succeeded { return }
        guard inside.status == 1 else { throw KeepProblem.other(Self.text(inside)) }
        let file = store.folder(lane.id) + Self.bundleName
        let made = try await reader.runner.run(
            ["bundle", "create", "--quiet", file, GitRef.heads + lane.branch, "^" + base.head], in: directory, timeout: 300
        )
        guard made.succeeded else { throw KeepProblem.other(Self.text(made)) }
        chmod(file, 0o600)
        guard try await isValid(file, for: lane), let digest = Self.digest(file) else { throw KeepProblem.changed }
        lane.bundle = digest
        lane.bytes += UInt64(max(0, DiskPath.information(file)?.st_size ?? 0))
    }

    func delete(_ lane: KeptLane, _ item: WorkItem) async -> BranchFate {
        guard let snapshot = try? await GitSnapshot.read(lane.repository, with: reader.runner),
              let branch = snapshot.local(lane.branch) else { return .kept(.changed) }
        guard branch.head == lane.head, branch.target.isEmpty else { return .kept(.changed) }
        guard !reader.isInUse(lane.branch, in: snapshot) else { return .kept(.inUse) }
        guard await reader.isProven(item, branch, snapshot) else { return .kept(.changed) }
        let result = try? await reader.runner.run(
            ["update-ref", "-d", GitRef.heads + lane.branch, lane.head], in: lane.repository.commonDirectory
        )
        return result?.succeeded == true ? .deleted : .kept(.changed)
    }

    func hasCommits(_ lane: KeptLane) async throws -> Bool {
        if lane.bundle != nil { return try await isIntact(lane) }
        let found = try await reader.runner.run(["cat-file", "-e", lane.head + "^{commit}"], in: lane.repository.commonDirectory)
        return found.succeeded
    }

    func bringCommits(_ lane: KeptLane) async throws {
        guard lane.bundle != nil else { return }
        guard try await isIntact(lane) else { throw RestoreProblem.copyDamaged }
        let file = store.folder(lane.id) + Self.bundleName
        let result = try await reader.runner.run(["bundle", "unbundle", file], in: lane.repository.commonDirectory, timeout: 300)
        guard result.succeeded else { throw RestoreProblem.commitMissing }
    }

    func makeBranch(_ lane: KeptLane) async throws {
        let none = String(repeating: "0", count: lane.head.count)
        let result = try await reader.runner.run(
            ["update-ref", GitRef.heads + lane.branch, lane.head, none], in: lane.repository.commonDirectory
        )
        guard result.succeeded else { throw RestoreProblem.other(Self.text(result)) }
    }

    func bringSettings(_ lane: KeptLane) async throws {
        let directory = lane.repository.commonDirectory
        guard !lane.upstream.isEmpty, try await settings(of: lane.branch, in: directory).isEmpty else { return }
        for setting in lane.upstream {
            let result = try await reader.runner.run(["config", "--local", "--add", setting.key, setting.value], in: directory)
            guard result.succeeded else { throw RestoreProblem.other(Self.text(result)) }
        }
    }

    private func isIntact(_ lane: KeptLane) async throws -> Bool {
        let file = store.folder(lane.id) + Self.bundleName
        guard Self.digest(file) == lane.bundle else { return false }
        return try await isValid(file, for: lane)
    }

    private func isValid(_ file: String, for lane: KeptLane) async throws -> Bool {
        let directory = lane.repository.commonDirectory
        let verified = try await reader.runner.run(["bundle", "verify", "--quiet", file], in: directory, timeout: 300)
        guard verified.succeeded else { return false }
        let heads = try await reader.runner.read(["bundle", "list-heads", file], in: directory).lines
        return heads == [lane.head + " " + GitRef.heads + lane.branch]
    }

    private func settings(of branch: String, in directory: String) async throws -> [BranchSetting] {
        let result = try await reader.runner.run(["config", "--local", "-z", "--get-regexp", "^branch\\."], in: directory)
        if result.status == 1 { return [] }
        guard result.succeeded else { throw KeepProblem.other(Self.text(result)) }
        let prefix = "branch." + branch + "."
        return result.output.fields.compactMap { field in
            let parts = field.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard let key = parts.first, key.hasPrefix(prefix), !key.dropFirst(prefix.count).contains(".") else { return nil }
            return BranchSetting(key: key, value: parts.count > 1 ? parts[1] : "true")
        }
    }

    private static func digest(_ path: String) -> String? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func text(_ result: CommandResult) -> String {
        let text = result.errorText.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "git" : text
    }
}

extension GitReader {
    func isInUse(_ branch: String, in snapshot: GitSnapshot) -> Bool {
        snapshot.worktrees.contains { entry in
            if entry.branch == branch { return true }
            let folder = entry.isMain && entry.isBare ? entry.path : GitFolder.directory(of: entry.path)
            guard let folder else { return !entry.isPrunable }
            return ["rebase-merge/head-name", "rebase-apply/head-name", "BISECT_START"].contains { name in
                guard let line = DiskPath.firstLine(folder + "/" + name) else { return false }
                return line == branch || line == GitRef.heads + branch
            }
        }
    }

    func isProven(_ item: WorkItem, _ branch: GitRef, _ snapshot: GitSnapshot) async -> Bool {
        guard snapshot.hasRemote, snapshot.remoteDefault != nil, branch.name != snapshot.defaultBranch else { return false }
        return (try? await mergeBlockers(item, branch, snapshot))?.isEmpty == true
    }
}
