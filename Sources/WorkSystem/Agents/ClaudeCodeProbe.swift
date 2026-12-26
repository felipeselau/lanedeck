import Foundation
import WorkCore

struct ClaudeCodeProbe: AgentProbe {
    private let claude: URL?
    private let timeout: TimeInterval
    private let processes: @Sendable (AgentArea) -> [AgentProcess]
    private let isAlive: @Sendable (Int32) -> Bool

    init(
        claude: URL? = ClaudeCodeProbe.find(),
        timeout: TimeInterval = 15,
        processes: @escaping @Sendable (AgentArea) -> [AgentProcess] = { AgentProcess.running(.claudeCode, in: $0) },
        isAlive: @escaping @Sendable (Int32) -> Bool = { ProcessTable.presence(of: $0) != .missing }
    ) {
        self.claude = claude
        self.timeout = timeout
        self.processes = processes
        self.isAlive = isAlive
    }

    static func find() -> URL? {
        let home = NSHomeDirectory()
        let usual = ["\(home)/.local/bin", "\(home)/.claude/local", "/opt/homebrew/bin", "/usr/local/bin"]
        let path = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        return (usual + path.filter { $0.hasPrefix("/") }).map { URL(fileURLWithPath: $0 + "/claude") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    func reading(near directories: [String], thorough: Bool) async -> AgentReading {
        let area = AgentArea(directories)
        let running = processes(area)
        guard thorough || !running.isEmpty else { return AgentReading(agents: []) }
        let answer = await sessions()
        var found = (answer ?? []).compactMap { session -> AgentPresence? in
            guard let given = session.cwd else { return nil }
            let directory = WatchedFolder.resolved(given)
            guard area.isNear(directory) else { return nil }
            if let pid = session.pid, !isAlive(pid) { return nil }
            return AgentPresence(
                kind: .claudeCode, activity: session.activity, workingDirectory: directory, pid: session.pid, session: session.sessionId
            )
        }
        let pids = Set(found.compactMap(\.pid))
        var folders = Set(found.map(\.workingDirectory))
        for process in running where !pids.contains(process.pid) && folders.insert(process.workingDirectory).inserted {
            found.append(AgentPresence(kind: .claudeCode, activity: .open, workingDirectory: process.workingDirectory, pid: process.pid))
        }
        return AgentReading(agents: found, isComplete: answer != nil || (claude == nil && running.isEmpty))
    }

    private func sessions() async -> [ClaudeSession]? {
        guard let claude else { return nil }
        let result = try? await Command.run(claude, ["agents", "--json"], in: FileManager.default.temporaryDirectory, timeout: timeout)
        guard let result, result.succeeded else { return nil }
        return ClaudeSession.decode(result.output)
    }
}

struct ClaudeSession {
    var cwd: String?
    var pid: Int32?
    var status: String?
    var state: String?
    var waitingFor: String?
    var sessionId: String?

    static func decode(_ data: Data) -> [ClaudeSession]? {
        guard let entries = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
        return entries.compactMap { $0 as? [String: Any] }.map { entry in
            ClaudeSession(
                cwd: entry["cwd"] as? String, pid: (entry["pid"] as? Int).flatMap(Int32.init(exactly:)),
                status: entry["status"] as? String, state: entry["state"] as? String,
                waitingFor: entry["waitingFor"] as? String, sessionId: entry["sessionId"] as? String
            )
        }
    }

    var activity: AgentActivity {
        switch (status, state) {
        case ("waiting", _): .waiting(reason)
        case ("busy", _): .working
        case (_, "blocked"): .waiting(.input)
        case ("idle", _): .idle
        case (nil, "working"): .working
        case (nil, "done"), (nil, "stopped"): .idle
        case (nil, "failed"): .failed
        default: .open
        }
    }

    private var reason: AgentActivity.Reason {
        switch waitingFor {
        case "permission prompt", "sandbox request": .permission
        case "input needed": .input
        default: .other
        }
    }
}
