import Foundation

enum GitProblem: Error, Equatable { case unreadable(String) }

struct GitRunner: Sendable {
    let git: URL
    let inherited: [String: String]

    private static let kept: Set<String> = ["GIT_CONFIG_GLOBAL", "GIT_CONFIG_SYSTEM", "GIT_CONFIG_NOSYSTEM"]
    private static let settings = [
        "core.fsmonitor=false", "core.quotePath=false", "core.hooksPath=/dev/null", "protocol.allow=never",
    ].flatMap { ["-c", $0] }

    func run(_ arguments: [String], in directory: String, timeout: TimeInterval = 30, settings: [String] = []) async throws -> CommandResult {
        let names = Set(ProcessInfo.processInfo.environment.keys).union(inherited.keys)
        let dropped = names.filter { $0.hasPrefix("GIT_") && !Self.kept.contains($0) }.sorted().flatMap { ["-u", $0] }
        let environment = [
            "GIT_OPTIONAL_LOCKS=0", "GIT_TERMINAL_PROMPT=0", "GIT_NO_LAZY_FETCH=1", "GIT_PAGER=cat", "LC_ALL=C",
            "GIT_CEILING_DIRECTORIES=" + DiskPath.parent(of: directory),
        ]
        let chosen = Self.settings + settings.flatMap { ["-c", $0] }
        return try await Command.run(
            URL(fileURLWithPath: "/usr/bin/env"), dropped + environment + [git.path] + chosen + ["-C", directory] + arguments,
            environment: inherited, timeout: timeout
        )
    }

    func read(_ arguments: [String], in directory: String, timeout: TimeInterval = 30) async throws -> Data {
        let result = try await run(arguments, in: directory, timeout: timeout)
        guard result.succeeded else { throw GitProblem.unreadable(arguments.first ?? "") }
        return result.output
    }
}

extension Data {
    var fields: [String] {
        var parts = split(separator: 0, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        if parts.last?.isEmpty == true { parts.removeLast() }
        return parts
    }

    var lines: [String] { String(decoding: self, as: UTF8.self).split(separator: "\n").map(String.init) }
}
