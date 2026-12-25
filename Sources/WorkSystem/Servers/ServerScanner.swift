import Darwin
import Foundation
import WorkCore

public actor ServerScanner {
    public struct Reading: Sendable {
        public var servers: [LocalServer]
        public var tools: [LocalServer]
    }

    public init() {}

    public func scan(inside directories: [String]) -> Reading {
        let folders = directories.map(Folder.init)
        var reading = Reading(servers: [], tools: [])
        for pid in ProcessTable.ownPIDs() {
            guard let process = ListeningProcess(pid: pid, where: { path in folders.contains { $0.contains(path) } }),
                  let effort = ProcessTable.effort(of: pid) else { continue }
            let server = LocalServer(
                identity: process.identity, name: process.name, ports: process.ports,
                workingDirectory: process.workingDirectory, usage: ServerUsage(cpu: nil, memory: effort.memory)
            )
            if process.isTool { reading.tools.append(server) } else { reading.servers.append(server) }
        }
        return reading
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
