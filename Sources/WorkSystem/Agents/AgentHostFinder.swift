import AppKit
import WorkCore

struct ProcessLink: Equatable {
    var parent: pid_t
    var start: ProcessStart
    var name: String
}

struct AgentHostFinder: Sendable {
    var link: @Sendable (pid_t) -> ProcessLink? = { ProcessTable.link(of: $0) }
    var app: @Sendable (pid_t) -> HostApp? = { NSRunningApplication(processIdentifier: $0).flatMap(HostApp.init) }
    var running: @Sendable (String) -> HostApp? = { bundle in
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).lazy.compactMap(HostApp.init).first
    }

    private static let sessions = [
        "tmux": "tmux", "screen": "screen", "SCREEN": "screen", "zellij": "zellij", "sshd": "ssh", "sshd-session": "ssh",
        "mosh-server": "mosh", "dtach": "dtach", "abduco": "abduco",
    ]

    func host(of pid: pid_t) -> AgentHost {
        guard var child = link(pid) else { return .unknown }
        var seen: Set<pid_t> = [pid]
        while child.parent > 1, seen.insert(child.parent).inserted, let parent = link(child.parent), !child.start.isBefore(parent.start) {
            if let session = Self.sessions[parent.name] { return .session(session) }
            if let app = app(child.parent) { return .app(app) }
            if parent.name.hasPrefix("iTermServer") { return running("com.googlecode.iterm2").map(AgentHost.app) ?? .unknown }
            child = parent
        }
        return .unknown
    }
}

extension HostApp {
    init?(_ app: NSRunningApplication) {
        guard app.activationPolicy == .regular, !app.isTerminated, let name = app.localizedName else { return nil }
        self.init(pid: app.processIdentifier, bundle: app.bundleIdentifier, name: name)
    }
}

public struct AgentLocator: Sendable {
    var finder = AgentHostFinder()
    var identity: @Sendable (pid_t) -> ProcessIdentity? = { ProcessTable.identity(of: $0) }

    public init() {}

    init(finder: AgentHostFinder, identity: @escaping @Sendable (pid_t) -> ProcessIdentity?) {
        self.finder = finder
        self.identity = identity
    }

    func placed(_ agent: AgentPresence) -> AgentPresence {
        guard let pid = agent.pid, let identity = identity(pid) else { return agent }
        var agent = agent
        agent.identity = identity
        agent.host = finder.host(of: pid)
        return agent
    }

    public func app(of agent: AgentPresence) -> HostApp? {
        guard case .app(let promised) = agent.host, let known = agent.identity, identity(known.pid) == known,
              case .app(let found) = finder.host(of: known.pid), found == promised else { return nil }
        return found
    }
}
