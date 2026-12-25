import Darwin
import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct ServerStopperTests {
    private let stopper = ServerStopper()

    @Test func stopsAServer() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.netcat(port: ServerSandbox.freePort(), in: sandbox.base)
        let server = try await sandbox.found(process, inside: sandbox.base)

        #expect(await stopper.stop(server) == .stopped)
        try await ended(process)
        #expect(process.terminationReason == .uncaughtSignal)
        #expect(process.terminationStatus == SIGTERM)
        #expect(await stopper.stop(server) == .changed)
    }

    @Test func leavesAStubbornServerUntilForced() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.perl("$SIG{TERM} = 'IGNORE';", ports: [ServerSandbox.freePort()], in: sandbox.base)
        let server = try await sandbox.found(process, inside: sandbox.base)

        #expect(await stopper.stop(server, patience: 0.4) == .stillRunning)
        #expect(process.isRunning)

        #expect(await stopper.stop(server, force: true) == .stopped)
        try await ended(process)
        #expect(process.terminationStatus == SIGKILL)
    }

    @Test func waitsForAServerThatClosesSlowly() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.perl(
            "$SIG{TERM} = sub { select(undef, undef, undef, 0.5); exit 0 };", ports: [ServerSandbox.freePort()], in: sandbox.base
        )
        let server = try await sandbox.found(process, inside: sandbox.base)
        #expect(await stopper.stop(server) == .stopped)
        try await ended(process)
        #expect(process.terminationReason == .exit)
    }

    @Test func signalsNothingWhenAnyFactDiffers() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.netcat(port: ServerSandbox.freePort(), in: sandbox.base)
        let server = try await sandbox.found(process, inside: sandbox.base)

        let changes: [(String, (inout LocalServer) -> Void)] = [
            ("start seconds", { $0.identity.startSeconds -= 1 }),
            ("start microseconds", { $0.identity.startMicroseconds += 1 }),
            ("command", { $0.identity.command += " " }),
            ("directory", { $0.workingDirectory += "-old" }),
            ("port", { $0.ports = [$0.ports[0] == 1 ? 2 : 1] }),
            ("no port", { $0.ports = [] }),
        ]
        for (fact, change) in changes {
            var altered = server
            change(&altered)
            for force in [false, true] {
                #expect(await stopper.stop(altered, force: force, patience: 0.2) == .changed, "\(fact)")
            }
        }
        try await Task.sleep(for: .milliseconds(200))
        #expect(process.isRunning)
        #expect(await stopper.stop(server) == .stopped)
    }

    @Test func oneOfTheRecordedPortsIsEnough() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.netcat(port: ServerSandbox.freePort(), in: sandbox.base)
        var server = try await sandbox.found(process, inside: sandbox.base)
        server.ports.insert(1, at: 0)
        #expect(await stopper.stop(server) == .stopped)
    }

    @Test func neverStopsATool() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.netcat(as: "gopls", port: ServerSandbox.freePort(), in: sandbox.base)
        let tool = try await sandbox.found(process, inside: sandbox.base)

        let reading = await ServerScanner().scan(inside: [sandbox.base.path])
        #expect(reading.tools.map(\.name) == ["gopls"])
        #expect(reading.servers.isEmpty)
        #expect(await stopper.stop(tool) == .notAllowed)
        #expect(await stopper.stop(tool, force: true) == .notAllowed)
        try await Task.sleep(for: .milliseconds(200))
        #expect(process.isRunning)
    }

    @Test func refusesItselfTheSystemAndOtherPeople() async throws {
        #expect(await stopper.stop(imaginary(pid: getpid())) == .notAllowed)
        for pid: pid_t in [1, 0, -1, -getpid()] {
            #expect(await stopper.stop(imaginary(pid: pid)) == .notAllowed)
        }
        #expect(await stopper.stop(imaginary(pid: try someoneElsesProcess())) == .notAllowed)
    }

    private func ended(_ process: Process) async throws {
        for _ in 0..<100 where process.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        try #require(!process.isRunning)
    }

    private func imaginary(pid: pid_t) -> LocalServer {
        LocalServer(
            identity: ProcessIdentity(pid: pid, startSeconds: 0, startMicroseconds: 0, command: "imaginary"), name: "imaginary",
            ports: [], workingDirectory: "/imaginary", usage: ServerUsage(cpu: nil, memory: 0)
        )
    }

    private func someoneElsesProcess() throws -> pid_t {
        var pids = [pid_t](repeating: 0, count: 4096)
        let bytes = proc_listpids(UInt32(PROC_UID_ONLY), 0, &pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return try #require(pids.prefix(Int(bytes) / MemoryLayout<pid_t>.stride).first { $0 > 1 })
    }
}
