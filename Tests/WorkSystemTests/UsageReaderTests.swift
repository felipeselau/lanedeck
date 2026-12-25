import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct UsageReaderTests {
    private let fixture: UsageFixture
    private let reader: ClaudeUsageReader

    init() throws {
        fixture = try UsageFixture()
        reader = ClaudeUsageReader(projects: fixture.projects)
    }

    private func usage(_ session: String = UsageFixture.session) async -> SessionUsage? { await reader.usage(ofSession: session) }

    private func near(_ value: Double?, _ expected: Double) -> Bool { value.map { abs($0 - expected) < 1e-9 } ?? false }

    @Test func addsResponsesAndPricesEachWithItsOwnModel() async throws {
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(1_000, 2_000, read: 100_000, write5m: 10_000, write1h: 20_000))
                + UsageFixture.line("m2", request: "req_2", model: "claude-haiku-4-5-20251001", UsageFixture.usage(500, 100)),
            to: fixture.file()
        )
        let found = await usage()
        #expect(found?.tokens == TokenUsage(input: 1_500, output: 2_100, cacheRead: 100_000, cacheWrite5m: 10_000, cacheWrite1h: 20_000))
        #expect(near(found?.estimatedDollars, 0.275))
    }

    @Test func aRepeatedResponseCountsOnceWithItsLargestOutput() async throws {
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(10, 1)) + UsageFixture.line("m1", UsageFixture.usage(10, 300))
                + UsageFixture.line("m1", UsageFixture.usage(10, 40)) + UsageFixture.line("m1", request: "req_2", UsageFixture.usage(10, 5)),
            to: fixture.file()
        )
        #expect(await usage()?.tokens == TokenUsage(input: 20, output: 305))
    }

    @Test func aSessionContinuedInAnotherFolderCountsTheCopiedResponsesOnce() async throws {
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file())
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(10, 100)) + UsageFixture.line("m2", UsageFixture.usage(20, 200)),
            to: fixture.file(project: "-code-app-worktree")
        )
        #expect(await usage()?.tokens == TokenUsage(input: 30, output: 300))
    }

    @Test func aForkedSessionCountsItsOwnFileAndNotTheOriginal() async throws {
        let fork = "0a1b2c3d-0000-4000-8000-000000000002"
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(10, 100)) + UsageFixture.line("m2", UsageFixture.usage(20, 200)), to: fixture.file()
        )
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(10, 100)) + UsageFixture.line("m3", UsageFixture.usage(1, 2)), to: fixture.file(fork)
        )
        #expect(await usage(fork)?.tokens == TokenUsage(input: 11, output: 102))
    }

    @Test func subagentsAreIncludedAtAnyDepth() async throws {
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file())
        try fixture.write(UsageFixture.line("m2", UsageFixture.usage(1, 2)), to: fixture.subagent("agent-a"))
        try fixture.write(UsageFixture.line("m3", UsageFixture.usage(3, 4)), to: fixture.subagent("workflows/one/agent-b"))
        #expect(await usage()?.tokens == TokenUsage(input: 14, output: 106))
    }

    @Test func anUnknownModelGivesTokensWithoutAnEstimate() async throws {
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(10, 100)) + UsageFixture.line("m2", model: "claude-next-9", UsageFixture.usage(1, 2)),
            to: fixture.file()
        )
        #expect(await usage() == SessionUsage(tokens: TokenUsage(input: 11, output: 102), estimatedDollars: nil))
    }

    @Test func syntheticAnswersAreNotResponses() async throws {
        let synthetic = UsageFixture.line("m1", model: "<synthetic>", UsageFixture.usage(0, 0))
        try fixture.write(synthetic, to: fixture.file())
        #expect(await usage() == nil)
        try fixture.append(UsageFixture.line("m2", UsageFixture.usage(1_000, 0)), to: fixture.file())
        #expect(near(await usage()?.estimatedDollars, 0.004))
    }

    @Test func cacheWritesWithoutADurationAreFiveMinuteWrites() async throws {
        let counts = #"{"input_tokens":1,"output_tokens":2,"cache_creation_input_tokens":3000}"#
        try fixture.write(UsageFixture.line("m1", counts), to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 1, output: 2, cacheWrite5m: 3_000))
    }

    @Test func aHalfWrittenLineWaitsForItsEnd() async throws {
        let second = UsageFixture.line("m2", UsageFixture.usage(20, 200))
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)) + second.prefix(150), to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 10, output: 100))
        try fixture.append(String(second.dropFirst(150).dropLast()), to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 10, output: 100))
        try fixture.append("\n", to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 30, output: 300))
    }

    @Test func appendedResponsesAndNewSubagentsAreAdded() async throws {
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 10, output: 100))
        try fixture.append(
            UsageFixture.line("m1", UsageFixture.usage(10, 150)) + UsageFixture.line("m2", UsageFixture.usage(1, 1)), to: fixture.file()
        )
        try fixture.write(UsageFixture.line("m3", UsageFixture.usage(2, 2)), to: fixture.subagent("agent-a"))
        #expect(await usage()?.tokens == TokenUsage(input: 13, output: 153))
    }

    @Test func aFileThatShrankIsReadAgainFromTheStart() async throws {
        try fixture.write(
            UsageFixture.line("m1", UsageFixture.usage(10, 100)) + UsageFixture.line("m2", UsageFixture.usage(20, 200)), to: fixture.file()
        )
        #expect(await usage()?.tokens == TokenUsage(input: 30, output: 300))
        let handle = try FileHandle(forWritingTo: fixture.file())
        try handle.truncate(atOffset: 0)
        try handle.write(contentsOf: Data(UsageFixture.line("m3", UsageFixture.usage(1, 2)).utf8))
        try handle.close()
        #expect(await usage()?.tokens == TokenUsage(input: 1, output: 2))
    }

    @Test func aReplacedFileIsReadAgainEvenWhenItIsLonger() async throws {
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 10, output: 100))
        let other = fixture.base.appendingPathComponent("other")
        try fixture.write(
            UsageFixture.line("m2", UsageFixture.usage(1, 2)) + UsageFixture.line("m3", UsageFixture.usage(3, 4)), to: other
        )
        _ = try FileManager.default.replaceItemAt(fixture.file(), withItemAt: other)
        #expect(await usage()?.tokens == TokenUsage(input: 4, output: 6))
    }

    @Test func malformedLinesAndOtherRecordsAreSkipped() async throws {
        let person = #"{"type":"user","message":{"id":"m9","usage":{"input_tokens":5}}}"# + "\n"
        try fixture.write(
            "{\"usage\": broken\n\n" + person + UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file()
        )
        #expect(await usage()?.tokens == TokenUsage(input: 10, output: 100))
    }

    @Test func aLineLongerThanAReadIsStillFound() async throws {
        let padding = #"{"type":"user","text":""# + String(repeating: "x", count: 3_000_000) + "\"}\n"
        try fixture.write(padding + UsageFixture.line("m1", UsageFixture.usage(10, 100)) + padding, to: fixture.file())
        #expect(await usage()?.tokens == TokenUsage(input: 10, output: 100))
    }

    @Test func whatCannotBeReadIsUnavailableAndNotZero() async throws {
        #expect(await usage() == nil)
        try fixture.write(#"{"type":"user"}"# + "\n", to: fixture.file())
        #expect(await usage() == nil)
        try fixture.append(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file())
        #expect(await usage() != nil)
        try fixture.write(UsageFixture.line("m2", UsageFixture.usage(1, 1)), to: fixture.subagent("agent-a"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: fixture.subagent("agent-a").path)
        #expect(await usage() == nil)
        try FileManager.default.removeItem(at: fixture.projects)
        #expect(await usage() == nil)
    }

    @Test(arguments: ["", "../secret", "abc/def", "session", "0a1b.2c", "０a1b"])
    func onlyHexadecimalIdentifiersAreAccepted(id: String) async throws {
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: fixture.file(id))
        #expect(await usage(id) == nil)
    }

    @Test func aLinkToAnotherFileIsNotFollowed() async throws {
        let outside = fixture.base.appendingPathComponent("outside.jsonl")
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(10, 100)), to: outside)
        try fixture.write("", to: fixture.file("abc"))
        try FileManager.default.createSymbolicLink(at: fixture.file(), withDestinationURL: outside)
        #expect(await usage() == nil)
    }

    @Test func iterationsOfOtherModelsAreAddedAtTheirOwnPrice() async throws {
        let advice = #","iterations":[{"type":"message","input_tokens":1000,"output_tokens":100},"#
            + #"{"type":"advisor_message","model":"claude-fable-5-2","input_tokens":2000,"output_tokens":500}]"#
        try fixture.write(
            UsageFixture.line("m1", model: "claude-sonnet-5-6", UsageFixture.usage(1_000, 100, more: advice)), to: fixture.file()
        )
        let found = await usage()
        #expect(found?.tokens == TokenUsage(input: 3_000, output: 600))
        #expect(near(found?.estimatedDollars, 0.039))
    }

    @Test func compactionInsideAResponseIsAdded() async throws {
        let compaction = #","iterations":[{"type":"compaction","input_tokens":180000,"output_tokens":3500},"#
            + #"{"type":"message","input_tokens":23000,"output_tokens":1000}]"#
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(23_000, 1_000, more: compaction)), to: fixture.file())
        let found = await usage()
        #expect(found?.tokens == TokenUsage(input: 203_000, output: 4_500))
        #expect(near(found?.estimatedDollars, 0.902))
    }

    @Test(arguments: [
        (#","speed":"standard","service_tier":"standard","inference_geo":"not_available""#, 0.006),
        (#","speed":"fast","inference_geo":"global""#, 0.012),
        (#","inference_geo":"us""#, 0.0066),
        (#","server_tool_use":{"web_search_requests":3,"web_fetch_requests":2}"#, 0.036),
        (#","service_tier":"priority""#, nil),
        (#","speed":"turbo""#, nil),
        (#","inference_geo":"eu""#, nil),
        (#","iterations":[{"type":"message","input_tokens":9,"output_tokens":0},{"type":"fallback_message","input_tokens":1000,"output_tokens":100}]"#, nil),
    ] as [(String, Double?)])
    func whatChangesThePriceIsAppliedOrLeavesNoEstimate(more: String, dollars: Double?) async throws {
        try fixture.write(UsageFixture.line("m1", UsageFixture.usage(1_000, 100, more: more)), to: fixture.file())
        let found = await usage()
        #expect(found?.tokens.output == 100)
        if let dollars { #expect(near(found?.estimatedDollars, dollars)) } else { #expect(found?.estimatedDollars == nil) }
    }
}
