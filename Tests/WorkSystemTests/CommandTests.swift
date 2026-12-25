import Foundation
import Testing
@testable import WorkSystem

@Suite struct CommandTests {
    private let shell = URL(fileURLWithPath: "/bin/sh")

    @Test func readsMoreThanAPipeHolds() async throws {
        let result = try await Command.run(shell, ["-c", "head -c 300000 /dev/zero; echo oops >&2; exit 3"])
        #expect(result.output.count == 300_000)
        #expect(result.errorText == "oops\n")
        #expect(result.status == 3)
        #expect(!result.succeeded)
    }

    @Test func givesUpOnACommandThatHangs() async throws {
        let started = Date()
        let result = try await Command.run(shell, ["-c", "exec sleep 30"], timeout: 0.3)
        #expect(result.timedOut)
        #expect(!result.succeeded)
        #expect(Date().timeIntervalSince(started) < 25)
    }

    @Test func manyCommandsAtOnceAllFinish() async throws {
        let count = try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0..<60 { group.addTask { try await Command.run(URL(fileURLWithPath: "/usr/bin/true"), []).succeeded } }
            return try await group.reduce(0) { $0 + ($1 ? 1 : 0) }
        }
        #expect(count == 60)
    }

    @Test func missingProgramIsAnError() async {
        await #expect(throws: CommandProblem.self) { try await Command.run(URL(fileURLWithPath: "/nope"), []) }
    }
}
