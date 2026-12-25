import Foundation
import WorkCore

public struct GitHubReader: Sendable {
    public enum Access: Equatable, Sendable { case ready, notInstalled, signedOut }
    public enum Problem: Error, Equatable, Sendable { case notInstalled, signedOut, noAccess, offline, rateLimited, other(String) }

    private static let branchesPerRequest = 20
    private static let environment = [
        "GH_PROMPT_DISABLED": "1", "GH_NO_UPDATE_NOTIFIER": "1", "NO_COLOR": "1", "GH_PAGER": "cat", "GH_DEBUG": "0",
    ]

    private let gh: URL?
    private let folders: [String]
    private let timeout: TimeInterval

    public init(gh: URL? = nil) {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        self.init(gh: gh, folders: Self.folders(home: NSHomeDirectory(), path: path))
    }

    init(gh: URL?, timeout: TimeInterval = 20, folders: [String] = []) {
        self.gh = gh
        self.timeout = timeout
        self.folders = folders
    }

    static func folders(home: String, path: String) -> [String] {
        ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "/opt/local/bin", "/run/current-system/sw/bin"]
            + path.split(separator: ":").map(String.init).filter { $0.hasPrefix("/") }
    }

    public var isInstalled: Bool { locate() != nil }

    public func access() async -> Access {
        guard let result = try? await run(["auth", "status", "--hostname", "github.com"]) else { return .notInstalled }
        return result.succeeded || result.timedOut ? .ready : .signedOut
    }

    public func branches(_ names: [String], in repository: GitHubSlug) async throws -> [String: RemoteBranch] {
        var seen: Set<String> = []
        let wanted = names.filter { seen.insert($0).inserted }
        var found: [String: RemoteBranch] = [:]
        for start in stride(from: 0, to: wanted.count, by: Self.branchesPerRequest) {
            let page = Array(wanted[start..<min(start + Self.branchesPerRequest, wanted.count)])
            let answer = try await ask(GitHubQuery(page, owner: repository.owner, name: repository.name))
            for (index, name) in page.enumerated() { found[name] = answer.branch(index) }
        }
        return found
    }

    private func ask(_ query: GitHubQuery) async throws -> GitHubAnswer {
        let result = try await run(query.arguments)
        if result.timedOut { throw Problem.other("gh took too long") }
        if result.status == 4 { throw Problem.signedOut }
        let answer = try? JSONDecoder().decode(GitHubAnswer.self, from: result.output)
        if let answer, answer.data?.repository != nil { return answer }
        if let problem = answer?.problem ?? Self.problem(in: result.errorText) { throw problem }
        if result.status != 0 { throw Problem.other("gh failed with code \(result.status)") }
        throw answer?.data == nil ? Problem.other("unexpected answer") : .noAccess
    }

    private func run(_ arguments: [String]) async throws -> CommandResult {
        guard let tool = locate() else { throw Problem.notInstalled }
        do {
            return try await Command.run(
                tool, arguments, in: FileManager.default.temporaryDirectory, environment: Self.environment, timeout: timeout
            )
        } catch { throw Problem.notInstalled }
    }

    private func locate() -> URL? {
        let candidates = gh.map { [$0] } ?? folders.map { URL(fileURLWithPath: $0).appendingPathComponent("gh") }
        return candidates.first { candidate in
            var isFolder: ObjCBool = false
            return FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isFolder) && !isFolder.boolValue
                && FileManager.default.isExecutableFile(atPath: candidate.path)
        }
    }

    private static func problem(in errorText: String) -> Problem? {
        let text = errorText.lowercased()
        func mentions(_ parts: String...) -> Bool { parts.contains { text.contains($0) } }
        if mentions("http 401") { return .signedOut }
        if mentions("rate limit", "http 429") { return .rateLimited }
        if mentions("http 403") { return .noAccess }
        if mentions(
            "error connecting to", "dial tcp", "no such host", "network is unreachable", "i/o timeout", "tls handshake timeout",
            "connection reset", "connection refused"
        ) { return .offline }
        return nil
    }
}
