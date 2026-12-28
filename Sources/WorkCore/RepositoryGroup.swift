import Foundation

public struct RepositoryGroup: Equatable, Sendable, Identifiable {
    public var repository: Repository
    public var attention: [WorkItem]
    public var current: [WorkItem]
    public var quiet: [WorkItem]
    public var inactive: [WorkItem]
    public var ready: [WorkItem]
    public var isReadable: Bool
    public var lastActivity: Date

    public init(
        repository: Repository, attention: [WorkItem] = [], current: [WorkItem] = [], quiet: [WorkItem] = [],
        inactive: [WorkItem] = [], ready: [WorkItem] = [], isReadable: Bool = true, lastActivity: Date = .distantPast
    ) {
        self.repository = repository
        self.attention = attention
        self.current = current
        self.quiet = quiet
        self.inactive = inactive
        self.ready = ready
        self.isReadable = isReadable
        self.lastActivity = lastActivity
    }

    public var id: String { repository.id }
    public var items: [WorkItem] { attention + current + quiet + inactive }
    public var hasRows: Bool { !(current.isEmpty && quiet.isEmpty && inactive.isEmpty) }

    public static func precedes(_ left: Self, _ right: Self) -> Bool {
        if left.current.isEmpty != right.current.isEmpty { return right.current.isEmpty }
        if left.lastActivity != right.lastActivity { return left.lastActivity > right.lastActivity }
        return (left.repository.name, left.id) < (right.repository.name, right.id)
    }
}
