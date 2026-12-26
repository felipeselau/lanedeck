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
    case open
}

public enum AgentGroup: CaseIterable, Sendable { case waiting, working, unknown }

public struct AgentPresence: Hashable, Sendable {
    public var kind: AgentKind
    public var activity: AgentActivity
    public var workingDirectory: String
    public var pid: Int32?
    public var session: String?
    public var usage: SessionUsage?

    public init(
        kind: AgentKind, activity: AgentActivity, workingDirectory: String, pid: Int32? = nil, session: String? = nil,
        usage: SessionUsage? = nil
    ) {
        self.kind = kind
        self.activity = activity
        self.workingDirectory = workingDirectory
        self.pid = pid
        self.session = session
        self.usage = usage
    }

    public var rowID: String { session ?? "\(kind) \(pid.map(String.init) ?? workingDirectory)" }

    public var group: AgentGroup {
        switch activity {
        case .waiting: .waiting
        case .working: .working
        case .idle, .open: .unknown
        }
    }

    public var isWaiting: Bool { if case .waiting = activity { true } else { false } }

    public var rank: Int {
        switch activity {
        case .waiting: 0
        case .working: 1
        case .idle: 2
        case .open: 3
        }
    }
}
