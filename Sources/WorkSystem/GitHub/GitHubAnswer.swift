import Foundation
import WorkCore

struct GitHubAnswer: Decodable {
    struct Payload: Decodable { var repository: [String: Entry?]? }

    struct Entry: Decodable {
        var nodes: [Pull?]?
        var target: Commit?
    }

    struct Pull: Decodable {
        struct Commits: Decodable { var nodes: [Node?]? }
        struct Node: Decodable { var commit: Commit? }

        var number: Int
        var title: String
        var url: URL
        var state: String
        var isDraft: Bool
        var headRefOid: String
        var baseRefName: String
        var isCrossRepository: Bool
        var reviewDecision: String?
        var mergeable: String?
        var commits: Commits?
    }

    struct Commit: Decodable {
        var oid: String?
        var statusCheckRollup: Rollup?
    }

    struct Rollup: Decodable {
        struct Contexts: Decodable { var nodes: [Context?]? }

        var state: String
        var contexts: Contexts?
    }

    struct Context: Decodable {
        struct Suite: Decodable { var workflowRun: Run? }
        struct Run: Decodable {
            var event: String?
            var workflow: Workflow?
        }
        struct Workflow: Decodable { var name: String? }

        var name: String?
        var conclusion: String?
        var startedAt: String?
        var checkSuite: Suite?
        var context: String?
        var state: String?
    }

    struct Failure: Decodable {
        enum Step: Decodable {
            case field(String)
            case position

            init(from decoder: Decoder) throws {
                self = (try? decoder.singleValueContainer().decode(String.self)).map(Step.field) ?? .position
            }
        }

        var type: String?
        var path: [Step]?

        func concerns(_ field: String) -> Bool {
            (path ?? []).contains { if case .field(field) = $0 { true } else { false } }
        }
    }

    var data: Payload?
    var errors: [Failure]?

    var problem: GitHubReader.Problem? {
        let types = Set((errors ?? []).compactMap(\.type))
        if !types.isDisjoint(with: ["RATE_LIMITED", "RATE_LIMIT"]) { return .rateLimited }
        if !types.isDisjoint(with: ["NOT_FOUND", "FORBIDDEN", "INSUFFICIENT_SCOPES"]) { return .noAccess }
        return nil
    }

    func branch(_ index: Int) -> RemoteBranch? {
        let repository = data?.repository
        guard let nodes = repository?["p\(index)"]??.nodes else { return nil }
        let pulls = nodes.compactMap { $0 }.filter { !$0.isCrossRepository }
        let pull = pulls.first { $0.state == "OPEN" } ?? pulls.first
        let target = repository?["r\(index)"]??.target
        if pull == nil {
            let targetIsUnknown = target == nil && (errors ?? []).contains { $0.concerns("r\(index)") }
            if targetIsUnknown || nodes.contains(where: { $0 == nil }) { return nil }
        }
        let commit = pull == nil ? target : pull?.commits?.nodes?.first??.commit
        return RemoteBranch(
            pullRequest: pull?.value, checks: commit?.statusCheckRollup?.checks ?? .none, checkedCommit: commit?.oid
        )
    }
}

extension GitHubAnswer.Pull {
    var value: PullRequest {
        PullRequest(
            number: number, title: title, url: url, state: PullRequest.State(rawValue: state.lowercased()) ?? .closed,
            isDraft: isDraft, head: headRefOid, base: baseRefName, review: review, hasConflicts: mergeable == "CONFLICTING"
        )
    }

    private var review: PullRequest.Review {
        switch reviewDecision {
        case "APPROVED": .approved
        case "CHANGES_REQUESTED": .changesRequested
        case "REVIEW_REQUIRED": .required
        default: .none
        }
    }
}

extension GitHubAnswer.Rollup {
    var checks: CheckState {
        let names = failures
        switch state {
        case "SUCCESS": return .passed
        case "FAILURE", "ERROR": return .failed(names)
        default: return names.isEmpty ? .running : .failed(names)
        }
    }

    private var failures: [String] {
        let all = (contexts?.nodes ?? []).compactMap { $0 }
        var names: [String] = []
        for one in all where one.hasFailed && !all.contains(where: { $0.replaces(one) }) {
            if let name = one.name ?? one.context, !names.contains(name) { names.append(name) }
        }
        return Array(names.prefix(5))
    }
}

extension GitHubAnswer.Context {
    private static let failed: Set = ["FAILURE", "ERROR", "CANCELLED", "TIMED_OUT", "ACTION_REQUIRED", "STARTUP_FAILURE"]

    var hasFailed: Bool { Self.failed.contains(conclusion ?? state ?? "") }

    func replaces(_ other: Self) -> Bool {
        guard let name, name == other.name, let run = checkSuite?.workflowRun, let old = other.checkSuite?.workflowRun else { return false }
        guard run.event == old.event, run.workflow?.name == old.workflow?.name else { return false }
        guard let before = other.startedAt else { return false }
        return startedAt.map { $0 > before } ?? true
    }
}
