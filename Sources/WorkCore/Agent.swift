import Foundation

public enum AgentKind: String, CaseIterable, Sendable {
    case claudeCode, codex, cursor, openCode, gemini

    public var name: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .cursor: "Cursor"
        case .openCode: "OpenCode"
        case .gemini: "Gemini CLI"
        }
    }
}

public enum AgentActivity: Hashable, Sendable {
    public enum Reason: String, Sendable { case permission, input, other }

    case working
    case waiting(Reason)
    case idle
    case failed
    case open
}

public enum AgentGroup: CaseIterable, Sendable { case waiting, working, failed, stopped, unknown }

public struct AgentReading: Equatable, Sendable {
    public var agents: [AgentPresence]
    public var isComplete: Bool

    public init(agents: [AgentPresence], isComplete: Bool = true) {
        self.agents = agents
        self.isComplete = isComplete
    }
}

public struct HostApp: Hashable, Sendable {
    public var pid: Int32
    public var bundle: String?
    public var name: String

    public init(pid: Int32, bundle: String?, name: String) {
        self.pid = pid
        self.bundle = bundle
        self.name = name
    }
}

public enum AgentHost: Hashable, Sendable {
    case app(HostApp)
    case session(String)
    case unknown
}

public struct AgentPresence: Hashable, Sendable {
    public var kind: AgentKind
    public var activity: AgentActivity
    public var workingDirectory: String
    public var pid: Int32?
    public var session: String?
    public var usage: SessionUsage?
    public var identity: ProcessIdentity?
    public var host: AgentHost?

    public init(
        kind: AgentKind, activity: AgentActivity, workingDirectory: String, pid: Int32? = nil, session: String? = nil,
        usage: SessionUsage? = nil, identity: ProcessIdentity? = nil, host: AgentHost? = nil
    ) {
        self.kind = kind
        self.activity = activity
        self.workingDirectory = workingDirectory
        self.pid = pid
        self.session = session
        self.usage = usage
        self.identity = identity
        self.host = host
    }

    public var rowID: String { session ?? "\(kind) \(pid.map(String.init) ?? workingDirectory)" }

    public var group: AgentGroup {
        switch activity {
        case .waiting: .waiting
        case .working: .working
        case .failed: .failed
        case .idle: .stopped
        case .open: .unknown
        }
    }

    public var isWaiting: Bool { if case .waiting = activity { true } else { false } }

    public var rank: Int {
        switch activity {
        case .waiting: 0
        case .working: 1
        case .failed: 2
        case .idle: 3
        case .open: 4
        }
    }
}
