import Foundation

public struct RepositoryGroup: Equatable, Sendable, Identifiable {
    public var repository: Repository
    public var active: [WorkItem]
    public var quiet: [WorkItem]
    public var isReadable: Bool

    public init(repository: Repository, active: [WorkItem] = [], quiet: [WorkItem] = [], isReadable: Bool = true) {
        self.repository = repository
        self.active = active
        self.quiet = quiet
        self.isReadable = isReadable
    }

    public var id: String { repository.id }
    public var items: [WorkItem] { active + quiet }
    public var needsAttention: Bool { active.contains { $0.section == .attention } }

    private var lastActivity: Date { items.map(\.lastActivity).max() ?? .distantPast }

    public static func precedes(_ left: Self, _ right: Self) -> Bool {
        if left.needsAttention != right.needsAttention { return left.needsAttention }
        if left.active.isEmpty != right.active.isEmpty { return right.active.isEmpty }
        if left.lastActivity != right.lastActivity { return left.lastActivity > right.lastActivity }
        return (left.repository.name, left.id) < (right.repository.name, right.id)
    }
}
