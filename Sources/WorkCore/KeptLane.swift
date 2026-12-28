import Foundation

public enum KeepLimit: Codable, Hashable, Sendable {
    case largeFiles(Int)
    case submodules(Int)
    case folderSettings
}

public enum KeepProblem: Error, Equatable, Sendable {
    case noSpace
    case unreadable(String)
    case changed
    case busy
    case other(String)
}

public enum RestoreProblem: Error, Equatable, Sendable {
    case repositoryMissing
    case pathTaken
    case branchInUse(String)
    case branchMoved
    case changed
    case commitMissing
    case copyIncomplete
    case copyDamaged
    case filesInTheWay([String])
    case busy
    case other(String)
}

public enum BranchKeep: Equatable, Sendable {
    case inUse
    case changed
    case notSaved
}

public enum BranchFate: Equatable, Sendable {
    case untouched
    case deleted
    case kept(BranchKeep)
}

public struct BranchSetting: Codable, Equatable, Sendable {
    public var key: String
    public var value: String

    public init(key: String, value: String) {
        self.key = key
        self.value = value
    }
}

public struct RestorePlan: Equatable, Sendable {
    public var recreatesBranch: Bool
    public var isContinuing: Bool

    public init(recreatesBranch: Bool = false, isContinuing: Bool = false) {
        self.recreatesBranch = recreatesBranch
        self.isContinuing = isContinuing
    }
}

public struct KeptLane: Codable, Equatable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case copying, prepared, closed, interrupted, restoring, restored }

    public static let lifetime: TimeInterval = 30 * 24 * 60 * 60

    public var id: UUID
    public var state: State
    public var repository: Repository
    public var path: String
    public var branch: String
    public var head: String
    public var date: Date
    public var kept: [IgnoredEntry]
    public var left: [IgnoredEntry]
    public var bytes: UInt64
    public var limits: [KeepLimit]
    public var isComplete: Bool
    public var bundle: String?
    public var upstream: [BranchSetting] = []
    public var losesBranch = false

    public init(
        id: UUID = UUID(), state: State, repository: Repository, path: String, branch: String, head: String, date: Date,
        kept: [IgnoredEntry] = [], left: [IgnoredEntry] = [], bytes: UInt64 = 0, limits: [KeepLimit] = [], isComplete: Bool = false
    ) {
        self.id = id
        self.state = state
        self.repository = repository
        self.path = path
        self.branch = branch
        self.head = head
        self.date = date
        self.kept = kept
        self.left = left
        self.bytes = bytes
        self.limits = limits
        self.isComplete = isComplete
    }

    public var hasFolder: Bool { !path.isEmpty }

    public var expiry: Date { date.addingTimeInterval(Self.lifetime) }

    public var isSettled: Bool { state == .closed || state == .interrupted || state == .restored }

    public func hasExpired(at now: Date) -> Bool { isSettled && now >= expiry }
}
