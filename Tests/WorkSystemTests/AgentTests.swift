import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct AgentReadingTests {
    private func probe(
        _ body: String, processes: [AgentProcess] = [], dead: Set<Int32> = [], _ check: (ClaudeCodeProbe, URL) async throws -> Void
    ) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("agents-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = folder.appendingPathComponent("claude")
        try "#!/bin/sh\necho \"$@\" >> \"\(folder.path)/log\"\n\(body)\n".write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        try await check(ClaudeCodeProbe(claude: tool, timeout: 60, processes: { _ in processes }, isAlive: { !dead.contains($0) }), folder)
    }

    private func json(_ entries: String) -> String { "cat <<'JSON'\n[\(entries)]\nJSON" }

    @Test func readsWhatEachSessionIsDoing() async throws {
        let entries = """
        {"cwd":"/code/a","kind":"interactive","pid":11,"status":"busy","sessionId":"s1"},
        {"cwd":"/code/b/src","kind":"interactive","pid":12,"status":"waiting","waitingFor":"permission prompt"},
        {"cwd":"/code/c","kind":"background","pid":13,"status":"idle","state":"blocked"},
        {"cwd":"/code/d","kind":"background","state":"working"},
        {"cwd":"/code/e","kind":"interactive","pid":14,"status":"idle"},
        {"cwd":"/code/f","kind":"interactive","pid":15,"status":"dreaming"}
        """
        try await probe(json(entries)) { probe, folder in
            let found = await probe.agents(near: ["/code"], thorough: true)
            #expect(found.map(\.activity) == [.working, .waiting(.permission), .waiting(.input), .working, .idle, .open])
            #expect(found.first?.session == "s1")
            let log = try String(contentsOf: folder.appendingPathComponent("log"), encoding: .utf8)
            #expect(log == "agents --json\n")
        }
    }

    @Test func oddEntriesDoNotLoseTheOthers() async throws {
        let entries = #"7, {"pid":1}, {"cwd":5}, {"cwd":"/code/a","pid":"x","status":3}, {"cwd":"/code/b","status":"busy","extra":[1]}"#
        try await probe(json(entries)) { probe, _ in
            let found = await probe.agents(near: ["/code"], thorough: true)
            #expect(found.map(\.workingDirectory) == ["/code/a", "/code/b"])
            #expect(found.map(\.activity) == [.open, .working])
        }
    }

    @Test(arguments: ["echo \"error: unknown option '--json'\" >&2; exit 1", "echo hello", "echo '{}'"])
    func presenceSurvivesAnOldOrBrokenCommand(_ body: String) async throws {
        try await probe(body, processes: [AgentProcess(pid: 21, workingDirectory: "/code/a")]) { probe, _ in
            let found = await probe.agents(near: ["/code"], thorough: true)
            #expect(found == [AgentPresence(kind: .claudeCode, activity: .open, workingDirectory: "/code/a", pid: 21)])
        }
    }

    @Test(arguments: ["exit 1", "echo hello", "echo '{}'"])
    func aCommandThatDoesNotAnswerIsNotTakenAsNoAgents(_ body: String) async throws {
        try await probe(body) { probe, _ in #expect(await !probe.reading(near: ["/code"], thorough: true).isComplete) }
        try await probe(json("")) { probe, _ in #expect(await probe.reading(near: ["/code"], thorough: true).isComplete) }
    }

    @Test func aJobThatEndedSaysHow() async throws {
        let entries = [("done", "/code/a"), ("stopped", "/code/b"), ("failed", "/code/c")].map { #"{"cwd":"\#($1)","state":"\#($0)"}"# }
        try await probe(json(entries.joined(separator: ","))) { probe, _ in
            #expect(await probe.agents(near: ["/code"], thorough: true).map(\.activity) == [.idle, .idle, .failed])
        }
    }

    @Test func aSessionWhoseProcessEndedIsLeftOut() async throws {
        try await probe(json(#"{"cwd":"/code/a","pid":31,"status":"busy"}"#), dead: [31]) { probe, _ in
            #expect(await probe.agents(near: ["/code"], thorough: true).isEmpty)
        }
    }

    @Test func aSessionAndItsProcessAreOneAgent() async throws {
        let processes = [AgentProcess(pid: 41, workingDirectory: "/code/a"), AgentProcess(pid: 42, workingDirectory: "/code/a")]
        try await probe(json(#"{"cwd":"/code/a","pid":41,"status":"idle"}"#), processes: processes) { probe, _ in
            #expect(await probe.agents(near: ["/code"], thorough: true).map(\.activity) == [.idle])
        }
    }

    @Test func atRestTheCommandRunsOnlyWithAProcessNearby() async throws {
        try await probe(json("")) { probe, folder in
            _ = await probe.agents(near: ["/code"], thorough: false)
            #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("log").path))
        }
    }

    @Test func nearMeansInsideOrAboveButNotBeside() {
        let area = AgentArea(["/code/shop"])
        #expect(area.isNear("/code/shop/web"))
        #expect(area.isNear("/code"))
        #expect(!area.isNear("/code/shop-old"))
        #expect(!area.isNear("/other"))
        #expect(!area.isNear("/"))
    }

    @Test func recognisesAgentsByHowTheyAreStarted() {
        func kind(_ executable: String, _ values: [String]) -> AgentKind? {
            AgentProcess.kind(of: ProcessArguments(executable: executable, values: values))
        }
        #expect(kind("/opt/homebrew/bin/opencode", ["opencode"]) == .openCode)
        #expect(kind("/usr/local/bin/node", ["node", "/usr/local/bin/codex", "resume"]) == .codex)
        #expect(kind("/Users/you/.local/share/claude/versions/2.1.0", ["claude"]) == .claudeCode)
        let desktop = "/Users/you/Library/Application Support/Claude/claude-code/2/claude.app/Contents/MacOS/claude"
        #expect(kind(desktop, [desktop, "--output-format", "stream-json"]) == .claudeCode)
        #expect(kind("/Applications/Claude.app/Contents/MacOS/Claude", ["/Applications/Claude.app/Contents/MacOS/Claude"]) == nil)
        #expect(kind("/Applications/Claude.app/Contents/Helpers/disclaimer", ["disclaimer", desktop]) == nil)
        #expect(kind("/usr/local/bin/node", ["node", "/code/shop/node_modules/.bin/vite"]) == nil)
    }
}
