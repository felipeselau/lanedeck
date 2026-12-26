import Darwin
import Foundation
import Testing
import WorkCore
@testable import WorkSystem

struct SandboxProblem: Error { var reason: String }

final class ServerSandbox: @unchecked Sendable {
    let base: URL
    private let lock = NSLock()
    private var processes: [Process] = []

    init() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("server-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    func cleanUp() {
        for process in lock.withLock({ processes }) where process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            for _ in 0..<500 where process.isRunning { usleep(10_000) }
        }
        try? FileManager.default.removeItem(at: base)
    }

    func folder(_ name: String) throws -> URL {
        let url = base.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func resolved(_ url: URL) -> String {
        guard let path = realpath(url.path, nil) else { return url.path }
        defer { free(path) }
        return String(cString: path)
    }

    static func freePort() throws -> Int {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { throw SandboxProblem(reason: "socket") }
        defer { close(descriptor) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, length) == 0 && getsockname(descriptor, $0, &length) == 0
            }
        }
        guard bound else { throw SandboxProblem(reason: "bind") }
        return Int(UInt16(bigEndian: address.sin_port))
    }

    @discardableResult
    func start(_ program: String, as title: String? = nil, _ arguments: [String], in directory: URL) throws -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/perl")
        process.arguments = ["-e", "alarm 120; my $p = shift; exec { $p } @ARGV", program, title ?? program] + arguments
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        lock.withLock { processes.append(process) }
        return process
    }

    func netcat(as title: String? = nil, port: Int, in directory: URL) throws -> Process {
        try start("/usr/bin/nc", as: title, ["-l", "127.0.0.1", String(port)], in: directory)
    }

    func perl(
        _ setup: String = "", afterListening: String = "sleep 1 while 1;", script: String = "server.pl", as title: String? = nil,
        ports: [Int], in directory: URL
    ) throws -> Process {
        let file = directory.appendingPathComponent(script)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let source = """
        use IO::Socket::IP;
        \(setup)
        my @open = map { my $port = $_; map {
            IO::Socket::IP->new(LocalHost => $_, LocalPort => $port, Listen => 5, V6Only => 1) or die
        } ('::1', '127.0.0.1') } @ARGV;
        \(afterListening)
        """
        try Data(source.utf8).write(to: file)
        return try start("/usr/bin/perl", as: title, [file.path] + ports.map(String.init), in: directory)
    }

    func processorSeconds(of process: Process) throws -> Double {
        let output = Pipe()
        let reader = Process()
        reader.executableURL = URL(fileURLWithPath: "/bin/ps")
        reader.arguments = ["-o", "time=", "-p", String(process.processIdentifier)]
        reader.environment = ["LC_ALL": "C"]
        reader.standardOutput = output
        try reader.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        reader.waitUntilExit()
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":").map { Double($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { throw SandboxProblem(reason: "ps gave no processor time") }
        return parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
    }

    func found(_ process: Process, inside directory: URL, by scanner: ServerScanner = ServerScanner()) async throws -> LocalServer {
        for _ in 0..<200 {
            let reading = await scanner.scan(inside: [directory.path])
            if let server = (reading.servers + reading.tools).first(where: { $0.identity.pid == process.processIdentifier }) {
                return server
            }
            guard process.isRunning else { throw SandboxProblem(reason: "the test process ended early") }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw SandboxProblem(reason: "the test process was never found")
    }
}
