import Foundation
import Testing
import WorkCore
@testable import WorkSystem

final class GitSandbox: @unchecked Sendable {
    static let settings = ["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]

    let root: String
    let reader: GitReader
    var app: String { root + "/app" }
    var origin: String { root + "/origin.git" }
    var store: LaneStore { LaneStore(root: URL(fileURLWithPath: root + "/support/kept")) }
    var repository: Repository { Repository(commonDirectory: app + "/.git", name: "app") }

    init(empty: Bool = false) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("git-tests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        root = try #require(DiskPath.resolved(folder.path))
        reader = try #require(GitReader(git: nil, inherited: Self.settings))
        guard !empty else { return }
        let template = try Self.template.get()
        for name in ["origin.git", "app"] {
            try FileManager.default.copyItem(atPath: template.root + "/" + name, toPath: root + "/" + name)
        }
        let settings = try #require(DiskPath.text(app + "/.git/config"))
        try write(settings.replacingOccurrences(of: template.root, with: root), to: app + "/.git/config")
        try git(["update-index", "-q", "--refresh"], in: app)
    }

    private static let template: Result<GitSandbox, any Error> = Result {
        let box = try GitSandbox(empty: true)
        try box.prepare()
        atexit { try? FileManager.default.removeItem(atPath: (try? GitSandbox.template.get().root) ?? "") }
        return box
    }

    private func prepare() throws {
        try git(["init", "-q", "--bare", "origin.git"], in: root)
        try git(["init", "-q", "app"], in: root)
        for folder in [origin, app + "/.git"] { try? FileManager.default.removeItem(atPath: folder + "/hooks") }
        try write("readme\n", to: app + "/README")
        try write(".env\nnode_modules/\ndata/\n", to: app + "/.gitignore")
        try commit("First", in: app)
        try git(["remote", "add", "origin", origin], in: app)
        try git(["push", "-q", "-u", "origin", "main"], in: app)
    }

    deinit { try? FileManager.default.removeItem(atPath: root) }

    @discardableResult
    func git(_ arguments: [String], in folder: String, date: Date? = nil, failing: Bool = false) throws -> String {
        let process = Process()
        process.executableURL = reader.runner.git
        process.arguments = [
            "-c", "init.defaultBranch=main", "-c", "commit.gpgsign=false", "-c", "protocol.file.allow=always",
        ] + arguments
        process.currentDirectoryURL = URL(fileURLWithPath: folder)
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment.merge(Self.settings) { $1 }
        for role in ["AUTHOR", "COMMITTER"] {
            environment["GIT_\(role)_NAME"] = "Test"
            environment["GIT_\(role)_EMAIL"] = "test@example.invalid"
            if let date { environment["GIT_\(role)_DATE"] = "@\(Int(date.timeIntervalSince1970)) +0000" }
        }
        environment["GIT_EDITOR"] = "true"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        let ended = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in ended.signal() }
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ended.wait()
        if !failing { try #require(process.terminationStatus == 0, "git \(arguments): \(text)") }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func write(_ text: String, to path: String) throws {
        try FileManager.default.createDirectory(atPath: DiskPath.parent(of: path), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: URL(fileURLWithPath: path))
    }

    func commit(_ message: String, in folder: String, date: Date? = nil) throws {
        try git(["add", "-A"], in: folder)
        try git(["commit", "-q", "--allow-empty", "-m", message], in: folder, date: date)
    }

    func worktree(_ branch: String, folder: String? = nil) throws -> String {
        let path = root + "/" + (folder ?? "work-" + branch.replacingOccurrences(of: "/", with: "-"))
        try git(["worktree", "add", "-q", "--no-track", "-b", branch, path, "origin/main"], in: app)
        return path
    }

    func started(_ branch: String, folder: String? = nil) throws -> String {
        let path = try worktree(branch, folder: folder)
        try write(branch + "\n", to: path + "/feature.txt")
        try commit("Work on " + branch, in: path)
        return path
    }

    func merged(_ branch: String, folder: String? = nil) throws -> String {
        let path = try started(branch, folder: folder)
        try git(["push", "-q", "-u", "origin", branch], in: path)
        try merge(branch)
        return path
    }

    func merge(_ branch: String) throws {
        try git(["merge", "-q", "--no-ff", "--no-edit", branch], in: app)
        try git(["push", "-q", "origin", "main"], in: app)
    }

    func item(_ path: String, remote: RemoteBranch? = nil) async throws -> WorkItem {
        let state = try await reader.state(of: repository)
        let branch = try #require(state.branches.first { $0.worktree?.path == path })
        return WorkItem(
            repository: repository, github: state.github, defaultBranch: state.defaultBranch, hasRemote: state.hasRemote,
            branch: branch, remote: remote
        )
    }

    func contents(of folder: String) throws -> [String: Data] {
        var found: [String: Data] = [:]
        for case let name as String in try #require(FileManager.default.enumerator(atPath: folder)) {
            let path = folder + "/" + name
            found[name] = DiskPath.isRealDirectory(path) ? Data() : FileManager.default.contents(atPath: path) ?? Data("?".utf8)
        }
        return found
    }

    func wrapper(_ body: String) throws -> GitReader {
        let path = root + "/wrapped-git"
        try write("#!/bin/bash\necho \"$*\" >> '\(root)/calls'\n\(body)\nexec '\(reader.runner.git.path)' \"$@\"\n", to: path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return try #require(GitReader(git: URL(fileURLWithPath: path), inherited: Self.settings))
    }

    var calls: [String] { (DiskPath.text(root + "/calls") ?? "").split(separator: "\n").map(String.init) }
}

extension RepositoryState {
    func branch(_ name: String?) -> BranchState? { branches.first { $0.name == name } }
}
