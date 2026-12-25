import Foundation
import Testing
import WorkCore
@testable import WorkSystem

private let shop = GitHubSlug(owner: "acme", name: "shop")

private func answer(_ repository: String, errors: String? = nil) -> String {
    #"{"data":{"repository":\#(repository)}\#(errors.map { #","errors":\#($0)"# } ?? "")}"#
}

private func pull(
    _ number: Int = 7, state: String = "OPEN", draft: Bool = false, fork: Bool = false, review: String = "null",
    mergeable: String = "MERGEABLE", rollup: String = "null"
) -> String {
    """
    {"number":\(number),"title":"Add login","url":"https://github.com/acme/shop/pull/\(number)","state":"\(state)",
    "isDraft":\(draft),"headRefOid":"c0ffee\(number)","baseRefName":"main","isCrossRepository":\(fork),"reviewDecision":\(review),
    "mergeable":"\(mergeable)","commits":{"nodes":[{"commit":{"oid":"c0ffee\(number)","statusCheckRollup":\(rollup)}}]}}
    """
}

private func pulls(_ items: String..., ref: String = "null") -> String {
    #"{"p0":{"nodes":[\#(items.joined(separator: ","))]},"r0":\#(ref)}"#
}

private func run(
    _ name: String, _ conclusion: String?, started: String? = "2026-12-20T10:00:00Z", workflow: String = "CI"
) -> String {
    let ending = conclusion.map { #""\#($0)""# } ?? "null"
    let start = started.map { #""\#($0)""# } ?? "null"
    return """
    {"__typename":"CheckRun","name":"\(name)","conclusion":\(ending),"startedAt":\(start),
    "checkSuite":{"workflowRun":{"event":"push","workflow":{"name":"\(workflow)"}}}}
    """
}

private func status(_ context: String, _ state: String) -> String {
    #"{"__typename":"StatusContext","context":"\#(context)","state":"\#(state)"}"#
}

private func rollup(_ state: String, _ contexts: String...) -> String {
    #"{"state":"\#(state)","contexts":{"nodes":[\#(contexts.joined(separator: ","))]}}"#
}

private func read(_ json: String) async throws -> RemoteBranch? {
    let fake = try FakeGitHubTool(json)
    return try await GitHubReader(gh: fake.tool).branches(["login"], in: shop)["login"]
}

@Suite struct GitHubReaderTests {
    @Test func readsThePullRequestOfABranch() async throws {
        let found = try await read(answer(pulls(pull(rollup: rollup("SUCCESS", run("test", "SUCCESS"))))))
        #expect(found == RemoteBranch(
            pullRequest: PullRequest(
                number: 7, title: "Add login", url: URL(string: "https://github.com/acme/shop/pull/7")!, state: .open,
                isDraft: false, head: "c0ffee7", base: "main", review: .none, hasConflicts: false
            ),
            checks: .passed, checkedCommit: "c0ffee7"
        ))
    }

    @Test func readsReviewStateAndConflicts() async throws {
        let approved = try await read(answer(pulls(pull(draft: true, review: #""APPROVED""#, mergeable: "UNKNOWN"))))?.pullRequest
        #expect(approved?.review == .approved)
        #expect(approved?.isDraft == true)
        #expect(approved?.hasConflicts == false)
        let changes = try await read(answer(pulls(pull(review: #""CHANGES_REQUESTED""#, mergeable: "CONFLICTING"))))?.pullRequest
        #expect(changes?.review == .changesRequested)
        #expect(changes?.hasConflicts == true)
        let required = try await read(answer(pulls(pull(review: #""REVIEW_REQUIRED""#))))?.pullRequest
        #expect(required?.review == .required)
    }

    @Test func prefersTheOpenPullRequestThenTheMostRecentlyUpdated() async throws {
        let open = try await read(answer(pulls(pull(9, state: "MERGED"), pull(8), pull(7))))?.pullRequest
        #expect(open?.number == 8)
        let merged = try await read(answer(pulls(pull(9, state: "MERGED"), pull(8, state: "CLOSED"))))?.pullRequest
        #expect(merged?.number == 9)
        #expect(merged?.state == .merged)
        let closed = try await read(answer(pulls(pull(8, state: "CLOSED"), pull(7, state: "MERGED"))))?.pullRequest
        #expect(closed?.state == .closed)
    }

    @Test func ignoresAPullRequestFromAFork() async throws {
        let mixed = try await read(answer(pulls(pull(9, fork: true), pull(8, state: "MERGED"))))?.pullRequest
        #expect(mixed?.number == 8)
        let ref = #"{"target":{"oid":"abc","statusCheckRollup":\#(rollup("SUCCESS"))}}"#
        let alone = try await read(answer(pulls(pull(9, fork: true), ref: ref)))
        #expect(alone == RemoteBranch(checks: .passed, checkedCommit: "abc"))
    }

    @Test func withoutAPullRequestTheChecksAreTheBranchs() async throws {
        let ref = #"{"target":{"oid":"abc","statusCheckRollup":\#(rollup("PENDING", run("test", nil)))}}"#
        #expect(try await read(answer(pulls(ref: ref))) == RemoteBranch(checks: .running, checkedCommit: "abc"))
        let quiet = #"{"target":{"oid":"abc","statusCheckRollup":null}}"#
        #expect(try await read(answer(pulls(ref: quiet))) == RemoteBranch(checks: .none, checkedCommit: "abc"))
        #expect(try await read(answer(pulls())) == RemoteBranch())
    }

    @Test(arguments: [
        (rollup("SUCCESS", run("a", "SUCCESS"), run("b", "SKIPPED"), run("c", "NEUTRAL")), CheckState.passed),
        (rollup("PENDING", run("a", "SUCCESS"), run("b", nil)), .running),
        (rollup("EXPECTED"), .running),
        (rollup("FAILURE", run("a", "SUCCESS"), run("b", "FAILURE"), run("c", "SKIPPED"), run("d", "NEUTRAL")), .failed(["b"])),
        (rollup("ERROR", status("deploy", "ERROR"), status("lint", "FAILURE"), status("docs", "SUCCESS")), .failed(["deploy", "lint"])),
        (rollup("FAILURE", run("a", "CANCELLED"), run("b", "TIMED_OUT"), run("c", "ACTION_REQUIRED"), run("d", "STARTUP_FAILURE")),
         .failed(["a", "b", "c", "d"])),
        (rollup("PENDING", run("a", nil), run("b", "FAILURE")), .failed(["b"])),
        (rollup("PENDING", status("a", "PENDING"), status("b", "EXPECTED")), .running),
        (rollup("FAILURE", run("a", "FAILURE", workflow: "One"), run("a", "FAILURE", workflow: "Two"), run("b", "FAILURE"),
                run("c", "FAILURE"), run("d", "FAILURE"), run("e", "FAILURE"), run("f", "FAILURE")), .failed(["a", "b", "c", "d", "e"])),
        (#"{"state":"FAILURE","contexts":null}"#, .failed([])),
        (#"{"state":"FAILURE","contexts":{"nodes":[null,\#(run("b", "FAILURE"))]}}"#, .failed(["b"])),
        ("null", CheckState.none),
    ])
    func readsChecks(_ json: String, _ expected: CheckState) async throws {
        #expect(try await read(answer(pulls(pull(rollup: json))))?.checks == expected)
    }

    @Test func aRunThatWasStartedAgainReplacesTheEarlierOne() async throws {
        let again = rollup(
            "PENDING", run("test", "CANCELLED", started: "2026-12-20T10:00:00Z"), run("test", nil, started: "2026-12-20T11:00:00Z")
        )
        #expect(try await read(answer(pulls(pull(rollup: again))))?.checks == .running)
        let queued = rollup("PENDING", run("test", nil, started: nil), run("test", "CANCELLED"))
        #expect(try await read(answer(pulls(pull(rollup: queued))))?.checks == .running)
        let other = rollup("PENDING", run("test", "FAILURE", workflow: "CI"), run("test", nil, workflow: "Nightly"))
        #expect(try await read(answer(pulls(pull(rollup: other))))?.checks == .failed(["test"]))
    }

    @Test func namesTravelOnlyAsRawVariables() async throws {
        let names = [#"fix/"quote"#, "@me", "a b", "cost$HOME`id`", "x=y", "ação", "null", "{owner}"]
        let empty = (0..<names.count).map { #""p\#($0)":{"nodes":[]},"r\#($0)":null"# }.joined(separator: ",")
        let fake = try FakeGitHubTool(answer("{\(empty)}"))
        let found = try await GitHubReader(gh: fake.tool).branches(names, in: shop)
        #expect(Set(found.keys) == Set(names))
        let call = try #require(fake.calls.first)
        #expect(fake.calls.count == 1)
        #expect(call.arguments.prefix(4) == ["api", "graphql", "--hostname", "github.com"])
        #expect(Set(call.variables.values) == Set(["acme", "shop"] + names + names.map { "refs/heads/\($0)" }))
        #expect(!call.arguments.contains("-F"))
        for text in names + ["acme", "shop"] where text != "null" { #expect(!call.query.contains(text)) }
    }

    @Test func runsWithoutPromptsInANeutralFolder() async throws {
        let fake = try FakeGitHubTool(answer(pulls()))
        _ = try await GitHubReader(gh: fake.tool).branches(["login"], in: shop)
        let call = try #require(fake.calls.first)
        #expect(call.environment.isSuperset(of: ["GH_PROMPT_DISABLED=1", "GH_NO_UPDATE_NOTIFIER=1", "NO_COLOR=1", "GH_PAGER=cat"]))
        let neutral = try #require(realpath(FileManager.default.temporaryDirectory.path, nil))
        defer { free(neutral) }
        #expect(call.directory == String(cString: neutral))
    }

    @Test func asksForTwentyBranchesAtATime() async throws {
        let names = (0..<45).map { "branch-\($0)" }
        func page(_ range: Range<Int>) -> String {
            answer("{" + range.map { #""p\#($0 % 20)":{"nodes":[\#(pull($0))]},"r\#($0 % 20)":null"# }.joined(separator: ",") + "}")
        }
        let fake = try FakeGitHubTool(page(0..<20), page(20..<40), page(40..<45))
        let found = try await GitHubReader(gh: fake.tool).branches(names + ["branch-3"], in: shop)
        #expect(fake.calls.map { $0.variables.count } == [42, 42, 12])
        #expect(found.count == 45)
        for (number, name) in names.enumerated() { #expect(found[name]?.pullRequest?.number == number) }
    }

    @Test func asksNothingWhenThereAreNoBranches() async throws {
        let fake = try FakeGitHubTool()
        #expect(try await GitHubReader(gh: fake.tool).branches([], in: shop).isEmpty)
        #expect(fake.calls.isEmpty)
    }

    @Test func usesWhatCameInAPartialAnswer() async throws {
        let json = answer(
            #"{"p0":{"nodes":[\#(pull(7))]},"r0":null,"p1":null,"r1":null,"p2":{"nodes":[]},"r2":null,"p3":{"nodes":[null]},"r3":null}"#,
            errors: """
            [{"type":"FORBIDDEN","path":["repository","p1"],"message":"no"},
            {"type":"FORBIDDEN","path":["repository","r2","target"],"message":"no"},
            {"type":"FORBIDDEN","path":["repository","p3","nodes",0],"message":"no"}]
            """
        )
        let fake = try FakeGitHubTool(json, errors: "gh: no\n", status: 1)
        let found = try await GitHubReader(gh: fake.tool).branches(["a", "b", "c", "d"], in: shop)
        #expect(found["a"]?.pullRequest?.number == 7)
        #expect(Set(found.keys) == ["a"])
    }

    @Test func aPullRequestSurvivesWhenItsChecksAreForbidden() async throws {
        let json = answer(pulls(pull()), errors: """
        [{"type":"FORBIDDEN","path":["repository","p0","nodes",0,"commits","nodes",0,"commit","statusCheckRollup"],"message":"no"}]
        """)
        let fake = try FakeGitHubTool(json, errors: "gh: no\n", status: 1)
        let found = try await GitHubReader(gh: fake.tool).branches(["login"], in: shop)
        #expect(found["login"]?.pullRequest?.number == 7)
        #expect(found["login"]?.checks == CheckState.none)
    }

    private static let secret = "gho_0123456789abcdefSECRET"

    @Test(arguments: [
        (#"{"data":{"repository":null},"errors":[{"type":"NOT_FOUND","path":["repository"],"message":"Could not resolve"}]}"#,
         "gh: Could not resolve to a Repository with the name 'acme/shop'.", 1, GitHubReader.Problem.noAccess),
        (#"{"data":{"repository":null},"errors":[{"type":"FORBIDDEN","path":["repository"],"message":"SAML"}]}"#, "gh: SAML", 1, .noAccess),
        (#"{"data":{"repository":null}}"#, "", 0, .noAccess),
        (#"{"message":"Bad credentials","status":"401"}"#, "gh: Bad credentials (HTTP 401)", 1, .signedOut),
        ("", "To get started with GitHub CLI, please run:  gh auth login", 4, .signedOut),
        ("", "error connecting to api.github.com\ncheck your internet connection or https://githubstatus.com", 1, .offline),
        ("", #"Post "https://api.github.com/graphql": dial tcp: lookup api.github.com: no such host"#, 1, .offline),
        ("", #"Post "https://api.github.com/graphql": net/http: TLS handshake timeout"#, 1, .offline),
        (#"{"errors":[{"type":"RATE_LIMITED","message":"API rate limit exceeded"}]}"#, "gh: API rate limit exceeded", 1, .rateLimited),
        (#"{"errors":[{"type":"RATE_LIMIT","message":"API rate limit exceeded"}]}"#, "", 1, .rateLimited),
        (#"{"message":"You have exceeded a secondary rate limit"}"#, "gh: You have exceeded a secondary rate limit (HTTP 403)", 1, .rateLimited),
        ("", "gh: Too many requests (HTTP 429)", 1, .rateLimited),
        (#"{"message":"Forbidden"}"#, "gh: Forbidden (HTTP 403)", 1, .noAccess),
        ("<html>", "gh: \(secret) (HTTP 502)", 1, .other("gh failed with code 1")),
        (#"{"errors":[{"type":"\#(secret)","message":"\#(secret)"}]}"#, secret, 1, .other("gh failed with code 1")),
        ("{\"data\":{\"repository\":{\"p0\":", "", 0, .other("unexpected answer")),
        (#"{"data":{"repository":{"p0":{"nodes":[{"number":"x"}]}}}}"#, "", 0, .other("unexpected answer")),
        ("", "", 0, .other("unexpected answer")),
    ])
    func namesTheProblem(_ json: String, _ errors: String, _ code: Int32, _ expected: GitHubReader.Problem) async throws {
        let fake = try FakeGitHubTool(json, errors: errors, status: code)
        await #expect(throws: expected) { try await GitHubReader(gh: fake.tool).branches(["login"], in: shop) }
    }

    @Test func aRepositoryNamedLikeAProblemIsStillJustNotFound() async throws {
        let json = #"{"data":{"repository":null},"errors":[{"type":"NOT_FOUND","path":["repository"],"message":"no"}]}"#
        let fake = try FakeGitHubTool(json, errors: "gh: Could not resolve 'acme/rate limit HTTP 401'", status: 1)
        await #expect(throws: GitHubReader.Problem.noAccess) { try await GitHubReader(gh: fake.tool).branches(["login"], in: shop) }
    }

    @Test func givesUpWhenItHangs() async throws {
        let fake = try FakeGitHubTool(before: "exec sleep 30")
        await #expect(throws: GitHubReader.Problem.other("gh took too long")) {
            try await GitHubReader(gh: fake.tool, timeout: 0.5).branches(["login"], in: shop)
        }
        #expect(await GitHubReader(gh: fake.tool, timeout: 0.5).access() == .ready)
    }

    @Test func accessFollowsTheExitCode() async throws {
        let signedIn = try FakeGitHubTool()
        #expect(await GitHubReader(gh: signedIn.tool).access() == .ready)
        #expect(signedIn.calls.map(\.arguments) == [["auth", "status", "--hostname", "github.com"]])
        let signedOut = try FakeGitHubTool(errors: "not logged in", status: 1)
        #expect(await GitHubReader(gh: signedOut.tool).access() == .signedOut)
    }

    @Test func aMissingToolIsNotInstalled() async throws {
        let missing = GitHubReader(gh: URL(fileURLWithPath: "/nope/gh"))
        #expect(await missing.access() == .notInstalled)
        await #expect(throws: GitHubReader.Problem.notInstalled) { try await missing.branches(["login"], in: shop) }
    }

    @Test func findsTheToolInTheFirstFolderThatHasOne() async throws {
        let first = try FakeGitHubTool()
        let second = try FakeGitHubTool()
        let decoy = FileManager.default.temporaryDirectory.appendingPathComponent("decoy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: decoy.appendingPathComponent("gh"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: decoy) }
        let folders = ["/nope", decoy.path, first.folder.path, second.folder.path]
        #expect(await GitHubReader(gh: nil, folders: folders).access() == .ready)
        #expect(first.calls.count == 1)
        #expect(second.calls.isEmpty)
        #expect(await GitHubReader(gh: nil, folders: ["/nope", decoy.path]).access() == .notInstalled)
    }

    @Test func looksInTheUsualFoldersBeforeThePath() {
        #expect(GitHubReader.folders(home: "/Users/ana", path: "/usr/bin:relative::/usr/local/bin:/opt/tools") == [
            "/opt/homebrew/bin", "/usr/local/bin", "/Users/ana/.local/bin", "/opt/local/bin", "/run/current-system/sw/bin",
            "/usr/bin", "/usr/local/bin", "/opt/tools",
        ])
    }
}
