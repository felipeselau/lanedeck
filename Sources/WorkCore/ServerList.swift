import Foundation

public enum ServerList {
    private static let inspector = 9229...9230
    private static let temporary = 49152...65535

    public static func ordered(_ ports: [Int]) -> [Int] {
        ports.sorted { (rank($0), $0) < (rank($1), $1) }
    }

    public static func withoutHelpers(_ servers: [LocalServer]) -> [LocalServer] {
        let main = servers.filter { $0.ports.contains { rank($0) == 0 } }
        return servers.filter { server in
            server.ports.contains { rank($0) == 0 }
                || !main.contains { $0.name == server.name && $0.workingDirectory == server.workingDirectory }
        }
    }

    private static func rank(_ port: Int) -> Int { inspector.contains(port) ? 2 : temporary.contains(port) ? 1 : 0 }
}
