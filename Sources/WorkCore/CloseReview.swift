import Foundation

public enum CloseBlocker: Hashable, Sendable {
    case noWorktree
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
    case changedOnDisk
    case agentInUse(AgentKind)
}

public struct IgnoredEntry: Hashable, Sendable {
    public var path: String
    public var isDirectory: Bool
    public var bytes: UInt64?

    public init(path: String, isDirectory: Bool, bytes: UInt64? = nil) {
        self.path = path
        self.isDirectory = isDirectory
        self.bytes = bytes
    }
}

public struct CloseReview: Equatable, Sendable {
    public var path: String
    public var branch: String?
    public var head: String
    public var blockers: [CloseBlocker]
    public var ignored: [IgnoredEntry]

    public init(path: String, branch: String?, head: String, blockers: [CloseBlocker], ignored: [IgnoredEntry]) {
        self.path = path
        self.branch = branch
        self.head = head
        self.blockers = blockers
        self.ignored = ignored
    }

    public var isAllowed: Bool { blockers.isEmpty }

    public var ignoredFilesFirst: [IgnoredEntry] { ignored.filter { !$0.isDirectory } + ignored.filter(\.isDirectory) }
}
