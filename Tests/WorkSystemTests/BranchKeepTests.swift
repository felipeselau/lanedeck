import Foundation
import Testing
import WorkCore
@testable import WorkSystem

enum Merge: CaseIterable, Sendable { case ordinary, squash, rebase }

private extension GitSandbox {
    func finished(_ merge: Merge, _ branch: String = "topic") throws -> String {
        let path = try started(branch)
        try write("second\n", to: path + "/second-\(branch).txt")
        try commit("Second", in: path)
        try git(["push", "-q", "-u", "origin", branch], in: path)
        try write("other\n", to: app + "/other-\(branch).txt")
        try commit("Other", in: app)
        switch merge {
        case .ordinary: try git(["merge", "-q", "--no-ff", "--no-edit", branch], in: app)
        case .rebase: try git(["cherry-pick", "origin/main..\(branch)"], in: app)
        case .squash:
            try git(["merge", "-q", "--squash", branch], in: app)
            try git(["commit", "-q", "-m", "Squashed"], in: app)
        }
        try git(["push", "-q", "origin", "main"], in: app)
        try write("secret", to: path + "/.env")
        return path
    }

    func forget() throws {
        try git(["push", "-q", "origin", "--delete", "topic"], in: app)
        try git(["remote", "prune", "origin"], in: app)
        try git(["reflog", "expire", "--expire=now", "--expire-unreachable=now", "--all"], in: app)
        try git(["gc", "-q", "--prune=now"], in: app)
    }

    func has(_ commit: String) throws -> Bool { try !git(["cat-file", "-t", commit], in: app, failing: true).contains("fatal") }

    func branchItem(_ name: String) async throws -> WorkItem {
        let state = try await reader.state(of: repository)
        return WorkItem(
            repository: repository, github: state.github, defaultBranch: state.defaultBranch, hasRemote: state.hasRemote,
            branch: try #require((state.branches + state.merged).first { $0.name == name }), remote: try proof(name)
        )
    }
}

@Suite struct BranchKeepTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    @Test(arguments: Merge.allCases)
    func aMergedBranchLeavesAndComesBackEvenAfterACollection(_ merge: Merge) async throws {
        let path = try box.finished(merge)
        let head = try box.git(["rev-parse", "topic"], in: box.app)
        let before = try picture(of: path)
        let log = try box.git(["log", "--format=%H", "topic"], in: box.app)
        #expect(try await box.close(path, branch: true) == .closed(.deleted))
        #expect(try box.git(["branch", "--list", "topic"], in: box.app) == "")
        #expect(try box.git(["ls-remote", "origin", "topic"], in: box.app).contains(head))
        try box.forget()
        #expect(try box.has(head) == (merge == .ordinary))
        let lane = try #require(await box.store.lanes().first)
        #expect((lane.bundle == nil) == (merge == .ordinary))
        #expect(lane.losesBranch)
        let plan = RestorePlan(recreatesBranch: true)
        #expect(await box.restorer().review(lane) == .success(plan))
        #expect(await box.restorer().restore(lane.id, confirmed: plan) == nil)
        #expect(try picture(of: path) == before)
        #expect(try box.git(["rev-parse", "HEAD"], in: path) == head)
        #expect(try box.git(["log", "--format=%H", "topic"], in: box.app) == log)
        #expect(try box.git(["fsck", "--connectivity-only"], in: box.app).contains("missing") == false)
        #expect(try box.git(["config", "branch.topic.remote"], in: box.app) == "origin")
    }

    @Test func theUpstreamComesBackWhenItsSettingIsGone() async throws {
        let path = try box.finished(.squash)
        #expect(try await box.close(path, branch: true) == .closed(.deleted))
        try box.git(["config", "--remove-section", "branch.topic"], in: box.app)
        let lane = try #require(await box.store.lanes().first)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan(recreatesBranch: true)) == nil)
        #expect(try box.git(["rev-parse", "--abbrev-ref", "topic@{u}"], in: box.app) == "origin/topic")
    }

    @Test(arguments: Merge.allCases)
    func aBranchWithoutFolderCanAlsoLeaveAndComeBack(_ merge: Merge) async throws {
        let path = try box.finished(merge)
        try FileManager.default.removeItem(atPath: path + "/.env")
        try box.git(["worktree", "remove", path], in: box.app)
        let item = try await box.branchItem("topic")
        let review = await box.reader.reviewClose(of: item)
        #expect(review.isAllowed && review.canDeleteBranch && !review.hasFolder)
        #expect(await box.closer().close(item, confirmed: review) == .refused(review))
        #expect(await box.closer().close(item, confirmed: review, removingBranch: true) == .closed(.deleted))
        try box.forget()
        let lane = try #require(await box.store.lanes().first)
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan(recreatesBranch: true)) == nil)
        #expect(try box.git(["rev-parse", "topic"], in: box.app) == item.branch.head)
        #expect(try box.git(["worktree", "list"], in: box.app).split(separator: "\n").count == 1)
    }

    @Test func forgottenBranchesAreFoundOnlyWhenMerged() async throws {
        let old = Date().addingTimeInterval(-90 * 86400)
        for name in ["done", "pending"] {
            let path = try box.worktree(name)
            try box.write(name, to: path + "/" + name)
            try box.commit(name, in: path, date: old)
            try box.git(["push", "-q", "-u", "origin", name], in: path)
            try box.git(["worktree", "remove", path], in: box.app)
        }
        try box.merge("done")
        let state = try await box.reader.state(of: box.repository)
        #expect(state.merged.map(\.name) == ["done"])
        #expect(state.branches.map(\.name) == ["main"])
        let group = WorkList.groups([state], remote: [:], servers: [])[0]
        #expect(group.ready.map(\.branch.name) == ["done"])
        #expect(group.items.map(\.branch.name) == ["main"])
    }

    @Test func theBranchStaysUnlessAsked() async throws {
        let path = try box.finished(.squash)
        #expect(try await box.close(path) == .closed(.untouched))
        #expect(try box.git(["branch", "--list", "topic"], in: box.app) != "")
    }

    @Test func aBranchWithWorkThatIsNotMergedIsNeverOffered() async throws {
        try box.git(["branch", "loose"], in: box.app)
        let started = try box.started("topic")
        try box.git(["push", "-q", "-u", "origin", "topic"], in: started)
        try box.git(["worktree", "remove", started], in: box.app)
        try box.git(["switch", "-q", "--detach"], in: box.app)
        for name in ["loose", "topic", "main"] {
            let review = await box.reader.reviewClose(of: try await box.branchItem(name))
            #expect(!review.isAllowed && !review.canDeleteBranch, "\(name)")
        }
    }

    @Test func aBranchWithCommitsNotPushedIsNeverOffered() async throws {
        let path = try box.finished(.rebase)
        try box.write("more\n", to: path + "/more.txt")
        try box.commit("More", in: path)
        let review = await box.reader.reviewClose(of: try await box.item(path))
        #expect(!review.isAllowed && !review.canDeleteBranch)
    }

    @Test(arguments: [KeepStage.prepared, .reviewed, .removed])
    func aBranchThatMovesStays(_ stage: KeepStage) async throws {
        let path = try box.finished(.squash)
        var store = box.store
        let app = box.app
        let git = box.reader.runner.git
        store.pause = { now in
            guard now == stage else { return }
            let process = try Process.run(git, arguments: ["-C", app, "update-ref", "refs/heads/topic", "refs/heads/main"])
            process.waitUntilExit()
        }
        let outcome = try await box.close(path, store, branch: true)
        if stage == .prepared { #expect(outcome == .notKept(.changed)) }
        #expect(outcome != .closed(.deleted))
        #expect(try box.git(["rev-parse", "topic"], in: box.app) == box.git(["rev-parse", "main"], in: box.app))
    }

    @Test func aBranchThatMovesInTheLastMomentIsKeptByGitItself() async throws {
        let path = try box.finished(.squash)
        let git = box.reader.runner.git.path
        let reader = try box.wrapper("case \"$*\" in *'update-ref -d'*) '\(git)' -C '\(box.app)' update-ref refs/heads/topic main;; esac")
        #expect(try await box.close(path, reader: reader, branch: true) == .closed(.kept(.changed)))
        #expect(try box.git(["rev-parse", "topic"], in: box.app) == box.git(["rev-parse", "main"], in: box.app))
        #expect(await box.store.lanes().map(\.losesBranch) == [false])
    }

    @Test func aBranchInUseElsewhereStays() async throws {
        let path = try box.finished(.squash)
        try box.git(["worktree", "add", "-q", "-f", box.root + "/twin", "topic"], in: box.app)
        #expect(await box.reader.reviewClose(of: try await box.item(path, remote: box.proof())).canDeleteBranch == false)
        #expect(try await box.close(path, branch: true) == .closed(.kept(.inUse)))
        #expect(try box.git(["symbolic-ref", "HEAD"], in: box.root + "/twin") == "refs/heads/topic")
        #expect(try box.git(["rev-parse", "HEAD"], in: box.root + "/twin") != "")
    }

    @Test func aBranchBeingRebasedOrBisectedElsewhereStays() async throws {
        let path = try box.finished(.squash)
        try box.git(["switch", "-q", "--detach"], in: path)
        let folder = try #require(GitFolder.directory(of: path))
        for (name, text) in [("rebase-merge/head-name", "refs/heads/topic\n"), ("BISECT_START", "topic\n")] {
            try box.write(text, to: folder + "/" + name)
            #expect(await box.reader.reviewClose(of: try await box.branchItem("topic")).blockers == [.changedOnDisk], "\(name)")
            try FileManager.default.removeItem(atPath: folder + "/" + name)
        }
        #expect(await box.reader.reviewClose(of: try await box.branchItem("topic")).canDeleteBranch)
    }

    @Test(arguments: ["bundle create", "bundle verify", "bundle list-heads"])
    func withoutABundleTheBranchStays(_ command: String) async throws {
        let path = try box.finished(.squash)
        let reader = try box.wrapper("case \"$*\" in *'\(command)'*) exit 1;; esac")
        #expect(try await box.close(path, reader: reader, branch: true) == .closed(.kept(.notSaved)))
        #expect(!DiskPath.exists(path))
        #expect(try box.git(["branch", "--list", "topic"], in: box.app) != "")
        let item = try await box.branchItem("topic")
        let review = await box.reader.reviewClose(of: item)
        guard case .notKept = await box.closer(reader: reader).close(item, confirmed: review, removingBranch: true) else {
            Issue.record("closed")
            return
        }
        #expect(try box.git(["branch", "--list", "topic"], in: box.app) != "")
        #expect(box.saved.count == 1)
    }

    @Test func aDamagedBundleIsNotUsed() async throws {
        let path = try box.finished(.squash)
        #expect(try await box.close(path, branch: true) == .closed(.deleted))
        let lane = try #require(await box.store.lanes().first)
        try box.forget()
        try box.write("broken", to: box.store.folder(lane.id) + BranchKeeper.bundleName)
        #expect(await box.restorer().review(lane) == .failure(.commitMissing))
        #expect(!DiskPath.exists(path))
    }

    @Test func anotherBranchWithTheSameNameIsNotTouched() async throws {
        let path = try box.finished(.squash)
        #expect(try await box.close(path, branch: true) == .closed(.deleted))
        try box.git(["branch", "topic", "main"], in: box.app)
        let lane = try #require(await box.store.lanes().first)
        #expect(await box.restorer().review(lane) == .failure(.branchMoved))
        #expect(await box.restorer().restore(lane.id, confirmed: RestorePlan(recreatesBranch: true)) == .branchMoved)
        #expect(try box.git(["rev-parse", "topic"], in: box.app) == box.git(["rev-parse", "main"], in: box.app))
    }

    @Test func onlyTheAllowedCommandsChangeTheRepository() async throws {
        let path = try box.finished(.squash)
        let reader = try box.wrapper("")
        #expect(try await box.close(path, reader: reader, branch: true) == .closed(.deleted))
        let lane = try #require(await box.store.lanes().first)
        #expect(await box.restorer(reader: reader).restore(lane.id, confirmed: RestorePlan(recreatesBranch: true)) == nil)
        let changing = ["worktree remove", "worktree add", "update-ref", "unbundle"].map { name in box.calls.filter { $0.contains(name) }.count }
        #expect(changing == [1, 1, 1, 1])
        #expect(!box.calls.contains { call in [" branch ", " fetch", "push", " gc", "--force", " -D"].contains { call.contains($0) } })
    }

    @Test(arguments: [KeepStage.prepared, .reviewed, .removed])
    func aBranchCleanupThatStoppedIsSettledByLookingAtTheBranch(_ stage: KeepStage) async throws {
        let path = try box.finished(.squash)
        try FileManager.default.removeItem(atPath: path + "/.env")
        try box.git(["worktree", "remove", path], in: box.app)
        let item = try await box.branchItem("topic")
        let review = await box.reader.reviewClose(of: item)
        _ = await box.closer(box.store(stoppingAt: stage)).close(item, confirmed: review, removingBranch: true)
        #expect(box.saved.count == 1)
        await box.store.tidy(with: nil)
        #expect(box.saved.count == 1)
        await box.store.tidy(with: box.reader)
        let isGone = try box.git(["branch", "--list", "topic"], in: box.app) == ""
        #expect(isGone == (stage == .removed))
        #expect(await box.store.lanes().map(\.state) == (isGone ? [.closed] : []))
    }
}
