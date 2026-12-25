import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct GitIntegrationTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    func integration(_ path: String) async throws -> Integration { try await box.item(path).branch.integration }

    @Test func aNewBranchIsUnstartedAndACommitOpensIt() async throws {
        let path = try box.worktree("topic")
        #expect(try await integration(path) == .unstarted)
        try box.commit("Work", in: path)
        #expect(try await integration(path) == .open)
    }

    @Test func aMergedBranchIsIntegrated() async throws {
        #expect(try await integration(box.merged("topic")) == .integrated)
    }

    @Test func aMergeThatWasNotPushedIsStillOpen() async throws {
        let path = try box.started("topic")
        try box.git(["merge", "-q", "--no-ff", "--no-edit", "topic"], in: box.app)
        #expect(try await integration(path) == .open)
    }

    @Test(arguments: ["merge", "rebase"])
    func bringingAnUnstartedBranchUpToDateIsNotWork(_ command: String) async throws {
        let path = try box.worktree("topic")
        try box.commit("Upstream", in: box.app)
        try box.git(["push", "-q"], in: box.app)
        try box.git([command, "-q", "origin/main"], in: path)
        #expect(try await integration(path) == .unstarted)
    }

    @Test func aBranchWithoutAReflogIsNotCalledIntegrated() async throws {
        let path = try box.merged("topic")
        try FileManager.default.removeItem(atPath: box.app + "/.git/logs/refs/heads/topic")
        #expect(try await integration(path) == .unstarted)
    }

    @Test func aRebaseMergedBranchIsIntegratedOnlyWhenEveryPatchIsThere() async throws {
        let path = try box.started("topic")
        try box.write("second\n", to: path + "/second.txt")
        try box.commit("Second", in: path)
        try box.write("other\n", to: box.app + "/other.txt")
        try box.commit("Other", in: box.app)
        try box.git(["cherry-pick", "topic~1"], in: box.app)
        try box.git(["push", "-q"], in: box.app)
        #expect(try await integration(path) == .open)
        try box.git(["cherry-pick", "topic"], in: box.app)
        try box.git(["push", "-q"], in: box.app)
        #expect(try await integration(path) == .integrated)
    }

    @Test func aMergeCommitWithItsOwnChangesKeepsTheBranchOpen() async throws {
        let path = try box.started("topic")
        try box.write("other\n", to: box.app + "/other.txt")
        try box.commit("Other", in: box.app)
        try box.git(["merge", "-q", "--no-ff", "--no-commit", "main"], in: path)
        try box.write("only in the merge\n", to: path + "/evil.txt")
        try box.commit("Merge", in: path)
        try box.git(["cherry-pick", "topic^1"], in: box.app)
        try box.git(["push", "-q"], in: box.app)
        #expect(try await integration(path) == .open)
    }

    @Test func anEmptyCommitIsNotProvenByAnotherEmptyCommit() async throws {
        let path = try box.worktree("topic")
        try box.commit("Empty here", in: path)
        try box.commit("Empty there", in: box.app)
        try box.git(["push", "-q"], in: box.app)
        #expect(try await integration(path) == .open)
    }

    @Test func aSquashMergeIsNotProvenByGitAlone() async throws {
        let path = try box.started("topic")
        try box.write("second\n", to: path + "/second.txt")
        try box.commit("Second", in: path)
        try box.git(["merge", "-q", "--squash", "topic"], in: box.app)
        try box.commit("Squashed", in: box.app)
        try box.git(["push", "-q"], in: box.app)
        #expect(try await integration(path) == .open)
    }
}
