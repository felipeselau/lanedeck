import Foundation
import WorkCore

struct WorkAlert: Equatable {
    enum Kind: String, CaseIterable { case waiting, stopped, checks }

    enum Target: Equatable {
        case lane(WorkItem.ID)
        case agent(String)

        init?(_ values: [AnyHashable: Any]) {
            if let agent = values["agent"] as? String {
                self = .agent(agent)
            } else if let repository = values["repository"] as? String {
                self = .lane(WorkItem.ID(repository: repository, branch: values["branch"] as? String, path: values["path"] as? String))
            } else {
                return nil
            }
        }

        var values: [String: String] {
            switch self {
            case .agent(let row): return ["agent": row]
            case .lane(let id):
                var values = ["repository": id.repository]
                values["branch"] = id.branch
                values["path"] = id.path
                return values
            }
        }
    }

    var kind: Kind
    var id: String
    var title: String
    var place: String?
    var sentence: String
    var target: Target
}

@MainActor
struct AlertWatch {
    struct Change: Equatable {
        var fresh: [WorkAlert] = []
        var settled: [String] = []
    }

    private var activities: [String: AgentActivity]?
    private var answered: Set<GitHubSlug> = []
    private var failed: Set<String> = []

    mutating func agents(_ rows: [WorkModel.Linked<AgentPresence>]) -> Change {
        let before = activities
        activities = (before ?? [:]).merging(rows.map { ($0.value.rowID, $0.value.activity) }) { $1 }
        guard let before else { return Change() }
        var change = Change()
        for row in rows {
            let past = before[row.value.rowID]
            let wasWaiting = if case .waiting? = past { true } else { false }
            switch row.value.activity {
            case .waiting where !wasWaiting: change.fresh.append(alert(.waiting, row))
            case .idle where past == .working, .failed where past == .working: change.fresh.append(alert(.stopped, row))
            case .waiting: break
            default: if wasWaiting { change.settled.append(Self.id(row.value)) }
            }
        }
        return change
    }

    mutating func checks(_ items: [WorkItem], answered now: Set<GitHubSlug>) -> Change {
        var change = Change()
        for item in items {
            guard let slug = item.github, now.contains(slug), !item.isIntegrated, case .failed(let names) = item.remote?.checks else { continue }
            let commit = item.remote?.checkedCommit ?? item.branch.head
            let id = "checks \(slug.owner)/\(slug.name) \(item.branch.name ?? "") \(commit)"
            guard failed.insert(id).inserted, answered.contains(slug) else { continue }
            change.fresh.append(WorkAlert(
                kind: .checks, id: id, title: StepText.title(item), place: item.repository.name, sentence: StepText.checks(names),
                target: .lane(item.id)
            ))
        }
        answered.formUnion(now)
        return change
    }

    private func alert(_ kind: WorkAlert.Kind, _ row: WorkModel.Linked<AgentPresence>) -> WorkAlert {
        WorkAlert(
            kind: kind, id: Self.id(row.value),
            title: row.item.map(StepText.title) ?? (row.value.workingDirectory as NSString).lastPathComponent,
            place: row.item?.repository.name, sentence: StepText.presence(row.value),
            target: row.item.map { .lane($0.id) } ?? .agent(row.value.rowID)
        )
    }

    private static func id(_ agent: AgentPresence) -> String { "agent \(agent.rowID)" }
}
