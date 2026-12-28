import Foundation
import Testing
import WorkCore
@testable import WorkSystem

private func refuses(
    _ box: GitSandbox, _ item: WorkItem, with expected: [CloseBlocker], at folder: String? = nil,
    sourceLocation: SourceLocation = #_sourceLocation
) async throws {
    let path = folder ?? item.branch.worktree?.path ?? box.app
    let before = try box.contents(of: path)
    let review = await box.reader.reviewClose(of: item)
    #expect(review.blockers == expected, sourceLocation: sourceLocation)
    let outcome = await WorktreeCloser(reader: box.reader, store: box.store).close(item, confirmed: review)
    #expect(outcome == .refused(review), sourceLocation: sourceLocation)
    #expect(try box.contents(of: path) == before, sourceLocation: sourceLocation)
}

@Suite struct GitCloseTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test func closesAnIntegratedWorktreeWithoutForceAndKeepsTheBranch() async throws {
        let path = try box.merged("ação/dois", folder: "pasta com espaço é")
        try box.write("secret", to: path + "/.env")
        try box.write("12345", to: path + "/node_modules/a/index.js")
        try box.write("123", to: path + "/node_modules/b/index.js")
        let item = try await box.item(path)
        let reader = try box.wrapper("")
        let review = await reader.reviewClose(of: item)
        #expect(review.isAllowed)
        #expect(review.ignored == [
            IgnoredEntry(path: ".env", isDirectory: false, bytes: 6),
            IgnoredEntry(path: "node_modules", isDirectory: true, bytes: 8),
        ])
        #expect(review.left.isEmpty)
        try box.write("more", to: path + "/node_modules/b/later.js")
        #expect(await WorktreeCloser(reader: reader, store: box.store).close(item, confirmed: review) == .closed(.untouched))
        #expect(!DiskPath.exists(path))
        #expect(try box.git(["rev-parse", "ação/dois"], in: box.app) == item.branch.head)
        let removals = box.calls.filter { $0.contains("worktree remove") }
        #expect(removals.count == 1)
        #expect(!box.calls.contains { $0.contains("--force") || $0.contains(" -f") })
    }

    @Test func aMergedPullRequestProvesOnlyItsOwnHeadAndBase() async throws {
        let path = try box.started("topic")
        let head = try box.git(["rev-parse", "topic"], in: box.app)
        func item(_ state: PullRequest.State, _ head: String, _ base: String) async throws -> WorkItem {
            let request = PullRequest(
                number: 1, title: "", url: URL(string: "https://github.com/o/r/pull/1")!, state: state, head: head, base: base
            )
            return try await box.item(path, remote: RemoteBranch(pullRequest: request))
        }
        let other = String(repeating: "a", count: 40)
        try await refuses(box, item(.open, head, "main"), with: [.notIntegrated, .unpushed(1)])
        try await refuses(box, item(.merged, other, "main"), with: [.notIntegrated, .unpushed(1)])
        try await refuses(box, item(.merged, head, "develop"), with: [.notIntegrated, .unpushed(1)])
        let proven = try await item(.merged, head, "main")
        let review = await box.reader.reviewClose(of: proven)
        #expect(review.isAllowed)
        try box.commit("After the merge", in: path)
        guard case .refused(let fresh) = await WorktreeCloser(reader: box.reader, store: box.store).close(proven, confirmed: review) else {
            Issue.record("closed")
            return
        }
        #expect(fresh.blockers == [.notIntegrated, .unpushed(2)])
        #expect(DiskPath.exists(path + "/feature.txt"))
    }
}

@Suite struct GitCloseHistoryBlockerTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test func noWorktree() async throws {
        try box.git(["branch", "topic"], in: box.app)
        let state = try await box.reader.state(of: box.repository)
        let item = WorkItem(repository: box.repository, branch: try #require(state.branch("topic")))
        try await refuses(box, item, with: [.notIntegrated])
    }

    @Test func mainWorktree() async throws {
        let path = try box.merged("topic")
        try box.git(["worktree", "remove", path], in: box.app)
        try box.git(["switch", "-q", "topic"], in: box.app)
        try await refuses(box, box.item(box.app), with: [.mainWorktree])
    }

    @Test func locked() async throws {
        let path = try box.merged("topic")
        try box.git(["worktree", "lock", path], in: box.app)
        try await refuses(box, box.item(path), with: [.locked])
    }

    @Test func detached() async throws {
        let path = try box.merged("topic")
        try box.git(["switch", "-q", "--detach"], in: path)
        try await refuses(box, box.item(path), with: [.detached])
    }

    @Test func operationInProgress() async throws {
        let path = try box.merged("topic")
        try box.git(["bisect", "start"], in: path)
        try await refuses(box, box.item(path), with: [.operationInProgress])
    }

    @Test func noRemote() async throws {
        let path = try box.merged("topic")
        try box.git(["remote", "remove", "origin"], in: box.app)
        try await refuses(box, box.item(path), with: [.noRemote, .notIntegrated])
    }

    @Test func notIntegrated() async throws {
        let path = try box.started("topic")
        try box.git(["push", "-q", "-u", "origin", "topic"], in: path)
        try await refuses(box, box.item(path), with: [.notIntegrated])
    }

    @Test func anUnstartedOrDefaultBranchIsNotIntegrated() async throws {
        try await refuses(box, box.item(box.worktree("topic")), with: [.notIntegrated])
        try box.git(["switch", "-q", "-c", "aside"], in: box.app)
        try box.git(["worktree", "add", "-q", box.root + "/default", "main"], in: box.app)
        try await refuses(box, box.item(box.root + "/default"), with: [.notIntegrated])
    }

    @Test func unpushed() async throws {
        let path = try box.started("topic")
        try box.write("other\n", to: box.app + "/other.txt")
        try box.commit("Other", in: box.app)
        try box.git(["cherry-pick", "topic"], in: box.app)
        try box.git(["push", "-q"], in: box.app)
        try await refuses(box, box.item(path), with: [.unpushed(1)])
    }

    @Test func changedOnDisk() async throws {
        let path = try box.merged("topic")
        let item = try await box.item(path)
        try box.git(["switch", "-q", "-c", "another"], in: path)
        try await refuses(box, item, with: [.changedOnDisk, .notIntegrated])
        try box.git(["switch", "-q", "topic"], in: path)
        try FileManager.default.moveItem(atPath: path, toPath: path + "-moved")
        try await refuses(box, item, with: [.changedOnDisk], at: path + "-moved")
        try FileManager.default.createSymbolicLink(atPath: path, withDestinationPath: path + "-moved")
        try await refuses(box, item, with: [.changedOnDisk], at: path + "-moved")
    }

    @Test func aFolderThatBecameAnotherRepositoryIsRefused() async throws {
        let path = try box.merged("topic")
        let item = try await box.item(path)
        try FileManager.default.removeItem(atPath: path)
        try box.git(["init", "-q", path], in: box.root)
        try box.write("precious", to: path + "/work.txt")
        try await refuses(box, item, with: [.changedOnDisk])
    }

    @Test func anythingUnreadableIsRefused() async throws {
        let path = try box.merged("topic")
        let item = try await box.item(path)
        let innocent = await box.reader.reviewClose(of: item)
        #expect(innocent.isAllowed)
        for command in ["status", "ls-files", "for-each-ref", "worktree list", "remote -v", "walk-reflogs"] {
            let reader = try box.wrapper("case \"$*\" in *'\(command)'*) exit 1;; esac")
            let review = await reader.reviewClose(of: item)
            #expect(review.blockers.contains(.changedOnDisk), "\(command)")
            #expect(await WorktreeCloser(reader: reader, store: box.store).close(item, confirmed: innocent) != .closed(.untouched))
            #expect(DiskPath.exists(path + "/feature.txt"))
        }
    }
}

@Suite struct GitCloseFileBlockerTests {
    let box: GitSandbox
    let path: String
    init() throws {
        box = try GitSandbox()
        path = try box.merged("topic")
    }

    @Test func uncommitted() async throws {
        try box.write("staged\n", to: path + "/README")
        try box.git(["add", "README"], in: path)
        try box.write("edited\n", to: path + "/feature.txt")
        try await refuses(box, box.item(path), with: [.uncommitted(2)])
    }

    @Test func untracked() async throws {
        try box.write("1", to: path + "/notes/a file.txt")
        try box.write("2", to: path + "/notes/é.txt")
        try box.git(["config", "status.showUntrackedFiles", "no"], in: box.app)
        try await refuses(box, box.item(path), with: [.untracked(2)])
    }

    @Test(arguments: ["--assume-unchanged", "--skip-worktree"])
    func hiddenChanges(_ flag: String) async throws {
        try box.git(["update-index", flag, "README", "feature.txt", ".gitignore"], in: path)
        #expect(await box.reader.reviewClose(of: try box.item(path)).isAllowed)
        try box.write("only here\n", to: path + "/README")
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path + "/feature.txt")
        try await refuses(box, box.item(path), with: [.hiddenChanges(2)])
    }

    @Test func aHiddenLinkThatChangedIsRefused() async throws {
        try FileManager.default.createSymbolicLink(atPath: path + "/link", withDestinationPath: "README")
        try box.commit("Link", in: path)
        try box.git(["push", "-q"], in: path)
        try box.merge("topic")
        try box.git(["update-index", "--assume-unchanged", "link"], in: path)
        #expect(await box.reader.reviewClose(of: try box.item(path)).isAllowed)
        try FileManager.default.removeItem(atPath: path + "/link")
        try FileManager.default.createSymbolicLink(atPath: path + "/link", withDestinationPath: "elsewhere")
        try await refuses(box, box.item(path), with: [.hiddenChanges(1)])
    }

    @Test(arguments: ["folder", "file", "parent"])
    func somethingGitCouldRemoveOnlyInPart(_ kind: String) async throws {
        try box.write("1", to: path + "/data/closed/file")
        let target = ["folder": path + "/data/closed", "file": path + "/data/closed/file", "parent": box.root][kind]!
        if kind == "file" { chflags(target, UInt32(UF_IMMUTABLE)) } else { chmod(target, 0o555) }
        defer { if kind == "file" { chflags(target, 0) } else { chmod(target, 0o755) } }
        try await refuses(box, box.item(path), with: [.unremovable(target)])
    }

    @Test func anotherWorktreeInside() async throws {
        let inner = path + "/node_modules/inner"
        try box.git(["worktree", "add", "-q", "--no-track", "-b", "inner", inner, "origin/main"], in: box.app)
        try await refuses(box, box.item(path), with: [.nestedRepository(inner)])
    }

    @Test func aRepositoryInAnIgnoredFolder() async throws {
        try box.git(["init", "-q", path + "/data/deep/project"], in: box.root)
        try box.git(["init", "-q", "--bare", path + "/data/store"], in: box.root)
        try await refuses(box, box.item(path), with: [
            .nestedRepository(path + "/data/deep/project"), .nestedRepository(path + "/data/store"),
        ])
    }

    @Test func aRepositoryInAnUntrackedFolder() async throws {
        try box.git(["init", "-q", path + "/project"], in: box.root)
        try box.commit("Inner", in: path + "/project")
        try await refuses(box, box.item(path), with: [.untracked(1), .nestedRepository(path + "/project")])
    }

    @Test func aRepositoryInsideATrackedFolder() async throws {
        try box.write("1", to: path + "/part/file.txt")
        try box.commit("Part", in: path)
        try box.git(["push", "-q"], in: path)
        try box.merge("topic")
        try box.git(["init", "-q", path + "/part"], in: box.root)
        try await refuses(box, box.item(path), with: [.nestedRepository(path + "/part")])
    }

    @Test func aRepositoryInsideInstalledPackagesDoesNotBlock() async throws {
        try box.git(["init", "-q", path + "/node_modules/package"], in: box.root)
        #expect(await box.reader.reviewClose(of: try box.item(path)).isAllowed)
    }

    @Test func aFolderThatCannotBeReadIsRefused() async throws {
        let item = try await box.item(path)
        try box.write("1", to: path + "/data/closed/file")
        chmod(path + "/data/closed", 0)
        let review = await box.reader.reviewClose(of: item)
        let outcome = await WorktreeCloser(reader: box.reader, store: box.store).close(item, confirmed: review)
        chmod(path + "/data/closed", 0o755)
        #expect(review.blockers.contains(.changedOnDisk))
        #expect(outcome != .closed(.untouched))
        #expect(DiskPath.exists(path + "/data/closed/file"))
    }

    @Test(arguments: ["later.txt", ".env"])
    func aFileWrittenAfterTheReviewIsRefused(_ name: String) async throws {
        let item = try await box.item(path)
        let review = await box.reader.reviewClose(of: item)
        #expect(review.isAllowed)
        try box.write("precious", to: path + "/" + name)
        let before = try box.contents(of: path)
        guard case .refused(let fresh) = await WorktreeCloser(reader: box.reader, store: box.store).close(item, confirmed: review) else {
            Issue.record("closed")
            return
        }
        #expect(fresh != review)
        #expect(try box.contents(of: path) == before)
    }

    @Test func aFileWrittenJustBeforeTheRemovalIsKeptByGitItself() async throws {
        let item = try await box.item(path)
        let review = await box.reader.reviewClose(of: item)
        let reader = try box.wrapper("case \"$*\" in *'worktree remove'*) echo precious > '\(path)/late.txt';; esac")
        guard case .failed = await WorktreeCloser(reader: reader, store: box.store).close(item, confirmed: review) else {
            Issue.record("closed")
            return
        }
        #expect(DiskPath.text(path + "/late.txt") == "precious\n")
        #expect(DiskPath.exists(path + "/feature.txt"))
    }

    @Test func aFolderThatTakesTooLongToMeasureHasNoSize() async throws {
        try FileManager.default.createDirectory(atPath: path + "/data", withIntermediateDirectories: true)
        for number in 0..<600 { close(open(path + "/data/\(number)", O_CREAT | O_WRONLY, 0o644)) }
        #expect(FolderWalk.size(of: path + "/data", deadline: .distantPast) == nil)
        #expect(FolderWalk.size(of: path + "/data", deadline: .distantFuture) == 0)
    }
}
