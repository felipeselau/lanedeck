import Foundation

public struct GitHubSlug: Hashable, Sendable {
    public var owner: String
    public var name: String

    public init(owner: String, name: String) {
        self.owner = owner
        self.name = name
    }

    public var url: URL { URL(string: "https://github.com/\(owner)/\(name)")! }
}

public struct Repository: Codable, Hashable, Sendable, Identifiable {
    public var commonDirectory: String
    public var name: String
    public var id: String { commonDirectory }

    public init(commonDirectory: String, name: String) {
        self.commonDirectory = commonDirectory
        self.name = name
    }

    public var folder: String { commonDirectory.hasSuffix("/.git") ? String(commonDirectory.dropLast(5)) : commonDirectory }
}

public struct WorktreeState: Equatable, Sendable {
    public enum Operation: String, Sendable { case merge, rebase, cherryPick, revert, bisect }

    public var path: String
    public var isMain: Bool
    public var isLocked: Bool
    public var changed: Int
    public var untracked: Int
    public var conflicted: Int
    public var operation: Operation?
    public var lastEdit: Date?
    public var lastMove: Date?

    public init(
        path: String, isMain: Bool, isLocked: Bool = false, changed: Int = 0, untracked: Int = 0, conflicted: Int = 0,
        operation: Operation? = nil, lastEdit: Date? = nil, lastMove: Date? = nil
    ) {
        self.path = path
        self.isMain = isMain
        self.isLocked = isLocked
        self.changed = changed
        self.untracked = untracked
        self.conflicted = conflicted
        self.operation = operation
        self.lastEdit = lastEdit
        self.lastMove = lastMove
    }

    public var uncommitted: Int { changed + untracked + conflicted }
}

public enum Integration: String, Sendable {
    case unstarted
    case open
    case integrated
}

public struct BranchState: Equatable, Sendable {
    public var name: String?
    public var head: String
    public var lastCommit: Date
    public var lastMove: Date?
    public var lastSubject: String
    public var isDefault: Bool
    public var hasRemoteBranch: Bool
    public var unpushed: Int
    public var behind: Int
    public var integration: Integration
    public var worktree: WorktreeState?

    public init(
        name: String?, head: String, lastCommit: Date, lastSubject: String = "", isDefault: Bool = false,
        hasRemoteBranch: Bool = true, unpushed: Int = 0, behind: Int = 0, integration: Integration = .open,
        worktree: WorktreeState? = nil, lastMove: Date? = nil
    ) {
        self.name = name
        self.head = head
        self.lastCommit = lastCommit
        self.lastSubject = lastSubject
        self.isDefault = isDefault
        self.hasRemoteBranch = hasRemoteBranch
        self.unpushed = unpushed
        self.behind = behind
        self.integration = integration
        self.worktree = worktree
        self.lastMove = lastMove
    }
}

public struct RepositoryState: Equatable, Sendable {
    public var repository: Repository
    public var defaultBranch: String?
    public var hasRemote: Bool
    public var github: GitHubSlug?
    public var branches: [BranchState]
    public var merged: [BranchState]

    public init(
        repository: Repository, defaultBranch: String?, hasRemote: Bool, github: GitHubSlug? = nil, branches: [BranchState],
        merged: [BranchState] = []
    ) {
        self.repository = repository
        self.defaultBranch = defaultBranch
        self.hasRemote = hasRemote
        self.github = github
        self.branches = branches
        self.merged = merged
    }
}

public struct ProcessIdentity: Hashable, Sendable {
    public var pid: Int32
    public var startSeconds: UInt64
    public var startMicroseconds: UInt64
    public var command: String

    public init(pid: Int32, startSeconds: UInt64, startMicroseconds: UInt64, command: String) {
        self.pid = pid
        self.startSeconds = startSeconds
        self.startMicroseconds = startMicroseconds
        self.command = command
    }
}

public struct ServerUsage: Equatable, Sendable {
    public var cpu: Double?
    public var memory: UInt64

    public init(cpu: Double?, memory: UInt64) {
        self.cpu = cpu
        self.memory = memory
    }
}

public struct LocalServer: Equatable, Sendable, Identifiable {
    public var identity: ProcessIdentity
    public var name: String
    public var ports: [Int]
    public var workingDirectory: String
    public var usage: ServerUsage
    public var id: ProcessIdentity { identity }

    public init(identity: ProcessIdentity, name: String, ports: [Int], workingDirectory: String, usage: ServerUsage) {
        self.identity = identity
        self.name = name
        self.ports = ports
        self.workingDirectory = workingDirectory
        self.usage = usage
    }
}

public enum CheckState: Equatable, Sendable {
    case none
    case running
    case passed
    case failed([String])
}

public struct PullRequest: Equatable, Sendable {
    public enum State: String, Sendable { case open, merged, closed }
    public enum Review: String, Sendable { case none, required, approved, changesRequested }

    public var number: Int
    public var title: String
    public var url: URL
    public var state: State
    public var isDraft: Bool
    public var head: String
    public var base: String
    public var review: Review
    public var hasConflicts: Bool

    public init(
        number: Int, title: String, url: URL, state: State = .open, isDraft: Bool = false, head: String, base: String,
        review: Review = .none, hasConflicts: Bool = false
    ) {
        self.number = number
        self.title = title
        self.url = url
        self.state = state
        self.isDraft = isDraft
        self.head = head
        self.base = base
        self.review = review
        self.hasConflicts = hasConflicts
    }
}

public struct RemoteBranch: Equatable, Sendable {
    public var pullRequest: PullRequest?
    public var checks: CheckState
    public var checkedCommit: String?

    public init(pullRequest: PullRequest? = nil, checks: CheckState = .none, checkedCommit: String? = nil) {
        self.pullRequest = pullRequest
        self.checks = checks
        self.checkedCommit = checkedCommit
    }
}

public struct WorkItem: Equatable, Sendable, Identifiable {
    public struct ID: Hashable, Sendable {
        public var repository: String
        public var branch: String?
        public var path: String?

        public init(repository: String, branch: String?, path: String?) {
            self.repository = repository
            self.branch = branch
            self.path = path
        }
    }

    public var repository: Repository
    public var github: GitHubSlug?
    public var defaultBranch: String?
    public var hasRemote: Bool
    public var branch: BranchState
    public var remote: RemoteBranch?
    public var servers: [LocalServer]
    public var agents: [AgentPresence]

    public init(
        repository: Repository, github: GitHubSlug? = nil, defaultBranch: String? = "main", hasRemote: Bool = true,
        branch: BranchState, remote: RemoteBranch? = nil, servers: [LocalServer] = [],
        agents: [AgentPresence] = []
    ) {
        self.repository = repository
        self.github = github
        self.defaultBranch = defaultBranch
        self.hasRemote = hasRemote
        self.branch = branch
        self.remote = remote
        self.servers = servers
        self.agents = agents
    }

    public var id: ID { ID(repository: repository.id, branch: branch.name, path: branch.worktree?.path) }
}
