import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct GitStateTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test func countsChangedUntrackedAndTheLastEdit() async throws {
        let path = try box.worktree("ação/com espaço".replacingOccurrences(of: " ", with: "-"), folder: "pasta com espaço")
        try box.write("changed\n", to: path + "/README")
        try box.write("1", to: path + "/novo/é um.txt")
        try box.write("2", to: path + "/novo/dois.txt")
        try box.git(["mv", ".gitignore", "renamed ignore"], in: path)
        let edit = Date(timeIntervalSince1970: 4_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: edit], ofItemAtPath: path + "/novo/é um.txt")
        let state = try await box.reader.state(of: box.repository)
        let branch = try #require(state.branch("ação/com-espaço"))
        let folder = try #require(branch.worktree)
        #expect(folder.path == path)
        #expect((folder.changed, folder.untracked, folder.conflicted) == (2, 2, 0))
        #expect(folder.lastEdit == edit)
        #expect(!folder.isMain && !folder.isLocked)
        #expect(state.branch("main")?.worktree?.isMain == true)
        #expect(state.branch("main")?.isDefault == true)
        #expect(state.branch("main")?.lastSubject == "First")
    }

    @Test func aBranchThatStartsWithADashWorks() async throws {
        try box.git(["update-ref", "refs/heads/-dash", "main"], in: box.app)
        #expect(try await box.reader.state(of: box.repository).branch("-dash")?.integration == .unstarted)
    }

    @Test func countsUnpushedAndBehindAgainstTheUpstream() async throws {
        let path = try box.started("topic")
        #expect(try await box.item(path).branch.unpushed == 1)
        #expect(try await box.item(path).branch.hasRemoteBranch == false)
        try box.git(["push", "-q", "-u", "origin", "topic"], in: path)
        #expect(try await box.item(path).branch.unpushed == 0)
        #expect(try await box.item(path).branch.hasRemoteBranch)
        try box.commit("Two", in: path)
        try box.git(["push", "-q"], in: path)
        try box.git(["reset", "-q", "--hard", "HEAD~2"], in: path)
        try box.commit("Other", in: path)
        let branch = try await box.item(path).branch
        #expect((branch.unpushed, branch.behind) == (1, 2))
    }

    @Test func anOldBranchWithoutAFolderIsReadOnlyWhenItHasLocalCommits() async throws {
        let old = Date().addingTimeInterval(-90 * 86400)
        for name in ["local", "pushed", "ahead"] {
            try box.git(["checkout", "-q", "-b", name, "main"], in: box.app)
            try box.write(name + "\n", to: box.app + "/" + name)
            try box.commit(name, in: box.app, date: old)
            if name != "local" { try box.git(["push", "-q", "-u", "origin", name], in: box.app) }
        }
        try box.write("more\n", to: box.app + "/ahead")
        try box.commit("More", in: box.app, date: old)
        try box.git(["checkout", "-q", "main"], in: box.app)
        let state = try await box.reader.state(of: box.repository)
        #expect(state.branch("local")?.unpushed == 1)
        #expect(state.branch("ahead")?.unpushed == 1)
        #expect(state.branch("pushed") == nil)
    }

    @Test func countingLocalCommitsIsNotRepeatedWhileNothingMoves() async throws {
        let old = Date().addingTimeInterval(-90 * 86400)
        try box.git(["checkout", "-q", "-b", "local"], in: box.app)
        try box.write("local\n", to: box.app + "/local")
        try box.commit("Local", in: box.app, date: old)
        try box.git(["checkout", "-q", "main"], in: box.app)
        let reader = try box.wrapper("")
        func counts() -> Int { box.calls.count { $0.contains("rev-list") && ($0.contains("--count") || $0.contains("--branches")) } }
        #expect(try await reader.state(of: box.repository).branch("local")?.unpushed == 1)
        let first = counts()
        #expect(first == 2)
        _ = try await reader.state(of: box.repository)
        #expect(counts() == first)
        try box.git(["push", "-q", "origin", "local"], in: box.app)
        #expect(try await reader.state(of: box.repository).branch("local") == nil)
    }

    @Test func anUpstreamThatIsGoneOrLocalDoesNotHideUnpushedCommits() async throws {
        let gone = try box.started("gone")
        try box.git(["push", "-q", "-u", "origin", "gone"], in: gone)
        try box.git(["update-ref", "-d", "refs/remotes/origin/gone"], in: box.app)
        #expect(try await box.item(gone).branch.unpushed == 1)
        let local = try box.started("local")
        try box.git(["branch", "-q", "--set-upstream-to=local", "local"], in: box.app, failing: true)
        try box.git(["config", "branch.local.remote", "."], in: box.app)
        try box.git(["config", "branch.local.merge", "refs/heads/gone"], in: box.app)
        #expect(try await box.item(local).branch.unpushed == 1)
    }

    @Test func listsRecentBranchesWithoutAWorktreeAndLeavesOldAndIntegratedOut() async throws {
        let start = try box.git(["rev-parse", "main"], in: box.app)
        for (name, days) in [("recent", 5.0), ("old", 45.0)] {
            try box.git(["switch", "-q", "-c", name, start], in: box.app)
            try box.commit(name, in: box.app, date: Date().addingTimeInterval(-days * 86400))
        }
        try box.git(["push", "-q", "origin", "old"], in: box.app)
        try box.git(["switch", "-q", "-c", "done", start], in: box.app)
        try box.commit("done", in: box.app)
        try box.git(["switch", "-q", "main"], in: box.app)
        try box.merge("done")
        let state = try await box.reader.state(of: box.repository)
        #expect(state.branches.map(\.name) == ["main", "recent"])
        #expect(state.branch("recent")?.worktree == nil)
        try box.git(["switch", "-q", "recent"], in: box.app)
        #expect(try await box.reader.state(of: box.repository).branches.map(\.name) == ["recent"])
    }

    @Test func aDetachedWorktreeHasNoName() async throws {
        let path = try box.started("topic")
        try box.git(["switch", "-q", "--detach"], in: path)
        let branch = try await box.item(path).branch
        #expect(branch.name == nil)
        #expect(branch.lastSubject == "Work on topic")
        #expect(branch.unpushed == 1)
        #expect(branch.integration == .open)
    }

    @Test func aMissingOrLockedWorktreeDoesNotFailTheRest() async throws {
        let missing = try box.started("missing")
        let locked = try box.started("locked")
        try box.git(["worktree", "lock", locked], in: box.app)
        try FileManager.default.removeItem(atPath: missing)
        let state = try await box.reader.state(of: box.repository)
        #expect(state.branch("locked")?.worktree?.isLocked == true)
        #expect(state.branch("missing")?.worktree == nil)
        try FileManager.default.removeItem(atPath: locked)
        #expect(try await box.reader.state(of: box.repository).branches.count == 3)
    }

    @Test func aRepositoryWithoutCommitsOrRemoteWorks() async throws {
        let empty = try GitSandbox(empty: true)
        try empty.git(["init", "-q", "app"], in: empty.root)
        try empty.write("1", to: empty.app + "/new")
        let state = try await empty.reader.state(of: empty.repository)
        #expect(state.defaultBranch == "main")
        #expect(!state.hasRemote)
        #expect(state.branches.map(\.name) == ["main"])
        #expect(state.branches.first?.worktree?.untracked == 1)
        try empty.commit("First", in: empty.app)
        try empty.git(["switch", "-q", "-c", "topic"], in: empty.app)
        try empty.commit("Second", in: empty.app)
        let topic = try #require(try await empty.reader.state(of: empty.repository).branch("topic"))
        #expect((topic.unpushed, topic.integration) == (0, .open))
    }

    @Test func readsTheOperationInProgress() async throws {
        let path = try box.started("topic")
        try box.write("first\n", to: path + "/README")
        try box.commit("Edit", in: path)
        try box.write("second\n", to: box.app + "/README")
        try box.commit("Other edit", in: box.app)
        let expected: [(String, WorktreeState.Operation)] = [
            ("merge", .merge), ("rebase", .rebase), ("cherry-pick", .cherryPick),
        ]
        for (command, operation) in expected {
            try box.git([command, "main"], in: path, failing: true)
            let folder = try await box.item(path).branch.worktree
            #expect(folder?.operation == operation)
            #expect(folder?.conflicted == 1)
            try box.git([command, "--abort"], in: path)
        }
        try box.git(["revert", "--no-edit", "HEAD~2"], in: path, failing: true)
        try box.git(["bisect", "start"], in: path)
        #expect(try await box.item(path).branch.worktree?.operation != nil)
    }

    @Test func aTrulyBrokenRepositoryThrows() async throws {
        await #expect(throws: (any Error).self) {
            try await box.reader.state(of: Repository(commonDirectory: box.root + "/nowhere", name: "x"))
        }
        try box.write("broken", to: box.app + "/.git/index")
        await #expect(throws: (any Error).self) { try await box.reader.state(of: box.repository) }
    }
}

@Suite struct GitRemoteTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test(arguments: [
        "https://github.com/owner/some.repo.git", "https://github.com/owner/some.repo", "https://github.com/owner/some.repo/",
        "https://user:p%40ss@github.com/owner/some.repo.git", "https://TOKEN@GitHub.com:443/owner/some.repo",
        "ssh://git@github.com/owner/some.repo.git", "ssh://git@ssh.github.com:443/owner/some.repo.git",
        "git@github.com:owner/some.repo.git", "git@github.com:owner/some.repo", "github.com:owner/some.repo.git",
    ])
    func readsTheGitHubAddress(_ url: String) async throws {
        try box.git(["remote", "set-url", "origin", url], in: box.app)
        #expect(try await box.reader.state(of: box.repository).github == GitHubSlug(owner: "owner", name: "some.repo"))
    }

    @Test(arguments: [
        "https://gitlab.com/owner/repo.git", "https://github.com.evil.example/owner/repo", "https://github.com@evil.example/owner/repo",
        "git@evil.example:github.com/repo", "https://github.com/owner", "https://github.com/owner/repo/extra",
        "/local/github.com/owner", "https://github.com/owner/re po", "https://github.com/../repo",
    ])
    func anythingElseIsNotGitHub(_ url: String) async throws {
        try box.git(["remote", "set-url", "origin", url], in: box.app)
        #expect(try await box.reader.state(of: box.repository).github == nil)
    }

    @Test func findsTheDefaultBranch() async throws {
        #expect(try await box.reader.state(of: box.repository).defaultBranch == "main")
        try box.git(["push", "-q", "origin", "main:release/next"], in: box.app)
        try box.git(["remote", "set-head", "origin", "release/next"], in: box.app)
        #expect(try await box.reader.state(of: box.repository).defaultBranch == "release/next")
        try box.git(["update-ref", "-d", "refs/remotes/origin/release/next"], in: box.app)
        #expect(try await box.reader.state(of: box.repository).defaultBranch == "main")
        try box.git(["remote", "rename", "origin", "home"], in: box.app)
        #expect(try await box.reader.state(of: box.repository).defaultBranch == "main")
    }
}
