import Foundation
import WorkCore
public struct GitReader: Sendable {
    public init?(git: URL? = nil) {}
    public func repositories(in roots: [URL]) async -> [Repository] { [] }
    public func state(of repository: Repository) async throws -> RepositoryState { throw CocoaError(.fileNoSuchFile) }
    public func reviewClose(of item: WorkItem) async -> CloseReview { CloseReview(path: "", branch: nil, head: "", blockers: [.changedOnDisk], ignored: []) }
}
public struct WorktreeCloser: Sendable {
    public init(reader: GitReader) {}
    public enum Outcome: Equatable, Sendable { case closed, refused(CloseReview), failed(String) }
    public func close(_ item: WorkItem, confirmed review: CloseReview) async -> Outcome { .refused(review) }
}
public actor ServerScanner {
    public init() {}
    public struct Reading: Sendable { public var servers: [LocalServer]; public var tools: [LocalServer]
        public init(servers: [LocalServer], tools: [LocalServer]) { self.servers = servers; self.tools = tools } }
    public func scan(inside directories: [String]) -> Reading { Reading(servers: [], tools: []) }
}
public struct ServerStopper: Sendable {
    public init() {}
    public enum Outcome: Equatable, Sendable { case stopped, stillRunning, changed, notAllowed }
    public func stop(_ server: LocalServer, force: Bool = false, patience: TimeInterval = 5) async -> Outcome { .notAllowed }
}
public struct AgentReader: Sendable {
    public init() {}
    public func agents(inside directories: [String], thorough: Bool) async -> [AgentPresence] { [] }
}
