import Foundation
import WorkCore

struct GitHistory: Sendable {
    let runner: GitRunner
    let directory: String
    let snapshot: GitSnapshot
    let cache: PatchCache
    let counts: AnswerCache<Int>

    func integrations(of branches: [GitRef]) async throws -> [String: Integration] {
        guard let target = snapshot.remoteDefault else { return [:] }
        let candidates = branches.filter { $0.name != snapshot.defaultBranch }
        guard !candidates.isEmpty else { return [:] }
        let merged = Set(
            try await runner.read(["for-each-ref", "--merged=" + target.head, "--format=%(refname)%00", "refs/heads"], in: directory)
                .fields.map { $0.trimmingCharacters(in: .newlines) }
        )
        let reachable = candidates.filter { merged.contains($0.fullName) }
        let started = reachable.isEmpty ? [] : try await branchesWithOwnCommits(reachable)

        return try await withThrowingTaskGroup(of: (String, Integration).self) { group in
            for branch in candidates {
                group.addTask {
                    if merged.contains(branch.fullName) {
                        return (branch.fullName, started.contains(branch.fullName) ? .integrated : .unstarted)
                    }
                    return (branch.fullName, await isEveryPatch(of: branch.head, in: target.head) ? .integrated : .open)
                }
            }
            return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    func unpushed(_ branch: GitRef) async throws -> Int {
        guard snapshot.hasRemote else { return 0 }
        if snapshot.remoteBranches[branch.upstream] != nil { return branch.ahead }
        return try await commitsOnNoRemote(branch.head)
    }

    func commitsOnNoRemote(_ head: String) async throws -> Int {
        guard snapshot.hasRemote else { return 0 }
        if snapshot.remoteBranches.values.contains(where: { $0.head == head }) { return 0 }
        let key = "count \(head) \(snapshot.remoteKey)"
        if let known = counts[key] { return known }
        let output = try await runner.read(["rev-list", "--count", head, "--not", "--remotes"], in: directory)
        guard let count = output.lines.first.flatMap({ Int($0) }) else { throw GitProblem.unreadable("rev-list") }
        counts[key] = count
        return count
    }

    func withLocalCommits(among branches: [GitRef]) async throws -> [GitRef] {
        guard snapshot.hasRemote, !branches.isEmpty else { return [] }
        func key(_ branch: GitRef) -> String { "local \(branch.head) \(snapshot.remoteKey)" }
        let untracked = branches.filter { snapshot.remoteBranches[$0.upstream] == nil }
        if untracked.contains(where: { counts[key($0)] == nil }) {
            let arguments = ["rev-list", "--simplify-by-decoration", "--branches", "--not", "--remotes"]
            let found = Set(try await runner.read(arguments, in: directory).lines.map { String($0) })
            for branch in untracked { counts[key(branch)] = found.contains(branch.head) ? 1 : 0 }
        }
        return branches.filter { snapshot.remoteBranches[$0.upstream] == nil ? counts[key($0)] ?? 1 > 0 : $0.ahead > 0 }
    }

    private func branchesWithOwnCommits(_ branches: [GitRef]) async throws -> Set<String> {
        let output = try await runner.read(
            ["log", "--walk-reflogs", "-z", "--no-show-signature", "--no-patch", "--format=%gD%x00%H%x00%gs"]
                + branches.map(\.fullName) + ["--"],
            in: directory
        )
        let fields = output.fields
        var found: Set<String> = []
        for start in stride(from: 0, to: fields.count - 2, by: 3) {
            guard let end = fields[start].range(of: "@{", options: .backwards) else { continue }
            if Self.isOwnCommit(fields[start + 2], result: fields[start + 1]) { found.insert(String(fields[start][..<end.lowerBound])) }
        }
        return found
    }

    private static func isOwnCommit(_ message: String, result: String) -> Bool {
        if message.hasSuffix(": fast-forward") || message.hasSuffix(": Fast-forward") { return false }
        if message.hasPrefix("rebase") || message.hasPrefix("pull") && message.contains("(finish)") {
            return !message.hasSuffix(" onto " + result)
        }
        if message.hasPrefix("merge ") || message.hasPrefix("pull") { return message.contains(": Merge made by") }
        return ["commit:", "commit (", "cherry-pick:", "revert:", "am:"].contains(where: message.hasPrefix)
    }

    private func isEveryPatch(of head: String, in target: String) async -> Bool {
        let key = head + " " + target
        if let known = cache[key] { return known }
        let arguments = ["rev-list", "--cherry-mark", "--right-only", target + "..." + head]
        guard let output = try? await runner.read(arguments, in: directory) else { return false }
        let marks = output.lines
        var answer = !marks.isEmpty && marks.allSatisfy { $0.hasPrefix("=") }
        if answer {
            guard let changes = await commitsWithChanges(from: target, to: head) else { return false }
            answer = changes == marks.count
        }
        cache[key] = answer
        return answer
    }

    private func commitsWithChanges(from target: String, to head: String) async -> Int? {
        let arguments = ["log", "--no-show-signature", "--no-renames", "--name-only", "--format=%x00%H", target + ".." + head, "--"]
        guard let output = try? await runner.read(arguments, in: directory) else { return nil }
        return output.fields.filter { $0.split(separator: "\n").count > 1 }.count
    }
}

typealias PatchCache = AnswerCache<Bool>

final class AnswerCache<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: Value] = [:]

    subscript(key: String) -> Value? {
        get { lock.withLock { answers[key] } }
        set {
            lock.withLock {
                if answers.count > 5000 { answers.removeAll() }
                answers[key] = newValue
            }
        }
    }
}
