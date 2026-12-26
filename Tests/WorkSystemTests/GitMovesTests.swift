import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct GitMovesTests {
    let box: GitSandbox
    init() throws { box = try GitSandbox() }

    private let old = Date(timeIntervalSince1970: 1_500_000_000)
    private let recent = Date(timeIntervalSince1970: 1_700_000_000)

    private func log(_ entries: [(Date, String)]) throws -> String {
        let path = box.root + "/log"
        let lines = entries.map { date, message in "0 1 Someone <a@example.invalid> \(Int(date.timeIntervalSince1970)) -0300\t\(message)\n" }
        try box.write(lines.joined(), to: path)
        return path
    }

    @Test(arguments: ["pull: Fast-forward", "pull --rebase (finish): returning to refs/heads/main", "merge origin/main: Fast-forward", "fetch origin a:a: fast-forward"])
    func whatOnlyBringsOthersWorkIsSkipped(_ message: String) throws {
        #expect(GitMoves.last(in: try log([(old, "commit: Mine"), (recent, message)])) == old)
        #expect(GitMoves.last(in: try log([(recent, message)])) == nil)
    }

    @Test(arguments: ["commit: A <b> c", "checkout: moving from main to topic", "merge topic: Merge made by the 'ort' strategy.", "reset: moving to HEAD~1"])
    func whatThePersonDidCounts(_ message: String) throws {
        #expect(GitMoves.last(in: try log([(old, "commit: First"), (recent, message)])) == recent)
    }

    @Test func aMissingOrBrokenLogSaysNothing() throws {
        #expect(GitMoves.last(in: box.root + "/none") == nil)
        #expect(GitMoves.last(in: box.root) == nil)
        try box.write("not a log\n\u{0}\n", to: box.root + "/broken")
        #expect(GitMoves.last(in: box.root + "/broken") == nil)
    }

    @Test func aLongLogIsReadPastItsLastPart() throws {
        let pulls = Array(repeating: (recent, "pull: Fast-forward"), count: 3000)
        #expect(GitMoves.last(in: try log([(old, "commit: Mine")] + pulls)) == old)
    }

    @Test func aBranchCreatedTodayFromAnOldCommitIsRecent() async throws {
        try box.commit("Old", in: box.app, date: old)
        try box.git(["push", "-q"], in: box.app)
        let path = try box.worktree("topic")
        let item = try await box.item(path)
        #expect(item.branch.lastCommit == old)
        #expect(abs(item.lastActivity.timeIntervalSinceNow) < 600)
    }

    @Test func aPullOfWorkByOthersIsNotActivity() async throws {
        let other = box.root + "/other"
        try box.git(["clone", "-q", box.origin, other], in: box.root)
        try box.commit("From someone else", in: other)
        try box.git(["push", "-q"], in: other)
        let head = box.app + "/.git/logs/HEAD", main = box.app + "/.git/logs/refs/heads/main"
        for path in [head, main] {
            let line = try #require(DiskPath.text(path)?.split(separator: "\n").last).replacing(#/> \d+ /#, with: "> 1500000000 ")
            try box.write(line + "\n", to: path)
        }
        try box.git(["pull", "-q"], in: box.app)
        let item = try await box.item(box.app)
        #expect(item.branch.lastSubject == "From someone else")
        #expect(item.lastActivity == old)
    }

    @Test func withoutLogsTheCommitDateIsUsed() async throws {
        try box.commit("Old", in: box.app, date: old)
        try FileManager.default.removeItem(atPath: box.app + "/.git/logs")
        #expect(try await box.item(box.app).lastActivity == old)
    }
}
