import Foundation

public enum CloseBlocker: Hashable, Sendable {
    case mainWorktree
    case locked
    case detached
    case operationInProgress
    case noRemote
    case notIntegrated
    case uncommitted(Int)
    case untracked(Int)
    case hiddenChanges(Int)
    case unpushed(Int)
    case nestedRepository(String)
    case unremovable(String)
    case changedOnDisk
    case agentInUse(AgentKind)
}

public struct IgnoredEntry: Codable, Hashable, Sendable {
    public var path: String
    public var isDirectory: Bool
    public var bytes: UInt64?
    public var recipe: String?

    public init(path: String, isDirectory: Bool, bytes: UInt64? = nil, recipe: String? = nil) {
        self.path = path
        self.isDirectory = isDirectory
        self.bytes = bytes
        self.recipe = recipe
    }
}

public struct CloseReview: Equatable, Sendable {
    public var path: String
    public var branch: String?
    public var head: String
    public var blockers: [CloseBlocker]
    public var ignored: [IgnoredEntry]
    public var limits: [KeepLimit]
    public var canDeleteBranch = false

    public init(
        path: String, branch: String?, head: String, blockers: [CloseBlocker], ignored: [IgnoredEntry], limits: [KeepLimit] = []
    ) {
        self.path = path
        self.branch = branch
        self.head = head
        self.blockers = blockers
        self.ignored = ignored
        self.limits = limits
    }

    public var hasFolder: Bool { !path.isEmpty }

    public var isAllowed: Bool { blockers.isEmpty }

    public var kept: [IgnoredEntry] {
        let kept = ignored.filter { $0.recipe == nil }
        return kept.filter { !$0.isDirectory } + kept.filter(\.isDirectory)
    }

    public var left: [IgnoredEntry] { ignored.filter { $0.recipe != nil } }
}
