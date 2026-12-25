import Darwin
import Foundation
import WorkCore

public actor ServerScanner {
    public struct Reading: Sendable {
        public var servers: [LocalServer]
        public var tools: [LocalServer]
    }

    private struct Measurement {
        var moment: UInt64
        var cpuNanoseconds: Double
        var percentage: Double?
    }

    private static let shortestInterval: UInt64 = 500_000_000
    private var measurements: [ProcessIdentity: Measurement] = [:]

    public init() {}

    public func scan(inside directories: [String]) -> Reading {
        let folders = directories.map(Folder.init)
        var reading = Reading(servers: [], tools: [])
        let pids = ProcessTable.ownPIDs()
        for pid in pids {
            guard let process = ListeningProcess(pid: pid, where: { path in folders.contains { $0.contains(path) } }),
                  let effort = ProcessTable.effort(of: pid) else { continue }
            let server = LocalServer(
                identity: process.identity, name: process.name, ports: process.ports,
                workingDirectory: process.workingDirectory, usage: ServerUsage(cpu: percentage(of: process.identity, after: effort), memory: effort.memory)
            )
            if process.isTool { reading.tools.append(server) } else { reading.servers.append(server) }
        }
        let alive = Set(pids)
        measurements = measurements.filter { alive.contains($0.key.pid) }
        return reading
    }

    private func percentage(of identity: ProcessIdentity, after effort: ProcessEffort) -> Double? {
        let now = DispatchTime.now().uptimeNanoseconds
        let previous = measurements[identity]
        if let previous, now - previous.moment < Self.shortestInterval { return previous.percentage }
        let percentage = previous.map {
            max(0, effort.cpuNanoseconds - $0.cpuNanoseconds) / Double(now - $0.moment) * 100
        }
        measurements[identity] = Measurement(moment: now, cpuNanoseconds: effort.cpuNanoseconds, percentage: percentage)
        return percentage
    }
}

private struct Folder {
    private let path: String
    private let prefix: String

    init(_ given: String) {
        if let real = realpath(given, nil) {
            path = String(cString: real)
            free(real)
        } else {
            path = given
        }
        prefix = path.hasSuffix("/") ? path : path + "/"
    }

    func contains(_ other: String) -> Bool { other == path || other.hasPrefix(prefix) }
}
