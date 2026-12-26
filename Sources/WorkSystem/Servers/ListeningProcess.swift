import Darwin
import Foundation
import WorkCore

struct ListeningProcess {
    var identity: ProcessIdentity
    var name: String
    var isTool: Bool
    var ports: [Int]
    var workingDirectory: String

    init?(pid: pid_t, where accepts: (String) -> Bool = { _ in true }) {
        guard let directory = ProcessTable.workingDirectory(of: pid), accepts(directory) else { return nil }
        guard let start = ProcessTable.start(of: pid) else { return nil }
        let ports = ProcessTable.listeningPorts(of: pid)
        guard !ports.isEmpty, let arguments = ProcessTable.arguments(of: pid), ProcessTable.start(of: pid) == start else { return nil }
        let program = ServerProgram(arguments)
        guard directory != "/" || program.isKnown else { return nil }
        identity = ProcessIdentity(
            pid: pid, startSeconds: start.seconds, startMicroseconds: start.microseconds, command: arguments.command
        )
        name = program.name
        isTool = program.isTool(listeningOn: ports)
        self.ports = ServerList.ordered(ports)
        workingDirectory = directory
    }
}
