import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct GitSafetyTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test func readingChangesNothingInTheRepository() async throws {
        let path = try box.merged("topic")
        try box.write("1", to: path + "/new.txt")
        try box.write("readme\n", to: path + "/README")
        let before = try box.contents(of: box.root)
        let item = try await box.item(path)
        _ = await box.reader.reviewClose(of: item)
        _ = await box.reader.repositories(in: [URL(fileURLWithPath: box.root)])
        #expect(try box.contents(of: box.root) == before)
    }

    @Test func ignoresInheritedGitVariables() async throws {
        let path = try box.started("topic")
        let inherited = GitSandbox.settings.merging([
            "GIT_DIR": "/nowhere", "GIT_WORK_TREE": "/nowhere", "GIT_INDEX_FILE": "/nowhere", "GIT_COMMON_DIR": "/nowhere",
            "GIT_OBJECT_DIRECTORY": "/nowhere", "GIT_NAMESPACE": "x",
        ]) { $1 }
        let reader = try #require(GitReader(git: nil, inherited: inherited))
        #expect(try await reader.state(of: box.repository).branch("topic")?.worktree?.path == path)
    }

    @Test func usesFewProcessesAndNoNetworkCommand() async throws {
        for number in 1...6 {
            let path = try box.started("topic\(number)")
            try box.git(["push", "-q", "-u", "origin", "topic\(number)"], in: path)
        }
        let reader = try box.wrapper("")
        _ = try await reader.state(of: box.repository)
        #expect(box.calls.count == 17)
        _ = try await reader.state(of: box.repository)
        #expect(box.calls.count == 28)
        #expect(!box.calls.contains { $0.contains(" fetch") || $0.contains(" pull") || $0.contains("ls-remote") })
    }

    @Test func doesNotRunHooksOrAFileMonitor() async throws {
        let marker = box.root + "/ran"
        let script = box.root + "/monitor"
        try box.write("#!/bin/sh\ntouch '\(marker)'\n", to: script)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
        try box.git(["config", "core.fsmonitor", script], in: box.app)
        _ = try await box.reader.state(of: box.repository)
        #expect(!DiskPath.exists(marker))
    }
}
