import Foundation
import WorkCore

public protocol AgentProbe: Sendable {
    func reading(near directories: [String], thorough: Bool) async -> AgentReading
}

extension AgentProbe {
    func agents(near directories: [String], thorough: Bool) async -> [AgentPresence] {
        await reading(near: directories, thorough: thorough).agents
    }
}

public struct AgentReader: Sendable {
    private let probes: [any AgentProbe]
    private let locator = AgentLocator()

    public init(probes: [any AgentProbe]? = nil) {
        self.probes = probes ?? [ClaudeCodeProbe()] + AgentKind.allCases.filter { $0 != .claudeCode }.map(ProcessProbe.init)
    }

    public func reading(near directories: [String], thorough: Bool) async -> AgentReading {
        guard !directories.isEmpty else { return AgentReading(agents: []) }
        return await withTaskGroup(of: (Int, AgentReading).self) { group in
            for (index, probe) in probes.enumerated() {
                group.addTask { (index, await probe.reading(near: directories, thorough: thorough)) }
            }
            let found = await group.reduce(into: [Int: AgentReading]()) { $0[$1.0] = $1.1 }
            return AgentReading(
                agents: probes.indices.flatMap { found[$0]?.agents ?? [] }.map(locator.placed), isComplete: found.values.allSatisfy(\.isComplete)
            )
        }
    }
}

struct AgentArea {
    private let folders: [WatchedFolder]

    init(_ directories: [String]) { folders = directories.map(WatchedFolder.init) }

    func isNear(_ path: String) -> Bool {
        guard path != "/", !path.isEmpty else { return false }
        let above = WatchedFolder(path)
        return folders.contains { $0.contains(path) || above.contains($0.path) }
    }
}

struct AgentProcess: Equatable {
    var pid: Int32
    var workingDirectory: String

    static func running(_ kind: AgentKind, in area: AgentArea) -> [AgentProcess] {
        ProcessTable.ownPIDs().compactMap { pid in
            guard let directory = ProcessTable.workingDirectory(of: pid), area.isNear(directory),
                  let arguments = ProcessTable.arguments(of: pid), Self.kind(of: arguments) == kind else { return nil }
            return AgentProcess(pid: pid, workingDirectory: directory)
        }
    }

    static func kind(of arguments: ProcessArguments) -> AgentKind? {
        guard !arguments.executable.hasPrefix("/Applications/") else { return nil }
        return switch ServerProgram(arguments).name {
        case "claude": .claudeCode
        case "codex": .codex
        case "cursor": .cursor
        case "opencode": .openCode
        case "gemini": .gemini
        default: nil
        }
    }
}

struct ProcessProbe: AgentProbe {
    let kind: AgentKind

    func reading(near directories: [String], thorough: Bool) async -> AgentReading {
        var folders: Set<String> = []
        return AgentReading(agents: AgentProcess.running(kind, in: AgentArea(directories)).filter { folders.insert($0.workingDirectory).inserted }.map {
            AgentPresence(kind: kind, activity: .open, workingDirectory: $0.workingDirectory, pid: $0.pid)
        })
    }
}
