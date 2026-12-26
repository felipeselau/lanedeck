import Foundation
import Testing
import WorkCore
@testable import WorkSystem

@Suite struct ServerScannerTests {
    @Test func findsAServerWithItsPortFolderAndCommand() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let shop = try sandbox.folder("shop/web")
        let port = try ServerSandbox.freePort()
        let started = Date()
        let process = try sandbox.netcat(port: port, in: shop)

        let server = try await sandbox.found(process, inside: sandbox.base.appendingPathComponent("shop"))

        #expect(server.ports == [port])
        #expect(server.workingDirectory == ServerSandbox.resolved(shop))
        #expect(server.identity.command == "/usr/bin/nc -l 127.0.0.1 \(port)")
        #expect(server.name == "nc")
        #expect(abs(Double(server.identity.startSeconds) - started.timeIntervalSince1970) < 5)
        #expect(server.usage.memory > 100_000)
        #expect(server.usage.memory < 100_000_000)
    }

    @Test func ignoresAFolderThatOnlySharesThePrefix() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let shop = try sandbox.folder("shop")
        let old = try sandbox.folder("shop-old")
        let process = try sandbox.netcat(port: ServerSandbox.freePort(), in: old)
        _ = try await sandbox.found(process, inside: old)

        let reading = await ServerScanner().scan(inside: [shop.path])
        #expect(reading.servers.isEmpty)
        #expect(reading.tools.isEmpty)
        #expect(await ServerScanner().scan(inside: []).servers.isEmpty)
    }

    @Test func followsASymbolicLinkToTheFolder() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let real = try sandbox.folder("real")
        let link = sandbox.base.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let process = try sandbox.netcat(port: ServerSandbox.freePort(), in: link)

        let server = try await sandbox.found(process, inside: link)
        #expect(server.workingDirectory == ServerSandbox.resolved(real))
    }

    @Test func listsEachPortOnceInOrder() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let ports = try [ServerSandbox.freePort(), ServerSandbox.freePort()]
        let process = try sandbox.perl(ports: ports.sorted(by: >), in: sandbox.base)
        _ = try await sandbox.found(process, inside: sandbox.base)
        try await Task.sleep(for: .milliseconds(300))

        let server = try await sandbox.found(process, inside: sandbox.base)
        #expect(server.ports == ports.sorted())
    }

    @Test func ignoresAProcessThatIsNotListening() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let process = try sandbox.start("/bin/sleep", ["60"], in: sandbox.base)
        try await Task.sleep(for: .milliseconds(300))
        let reading = await ServerScanner().scan(inside: [sandbox.base.path])
        #expect(process.isRunning)
        #expect(reading.servers.isEmpty && reading.tools.isEmpty)
    }

    @Test func measuresProcessorUseBetweenReadings() async throws {
        let sandbox = try ServerSandbox()
        defer { sandbox.cleanUp() }
        let busyFolder = try sandbox.folder("busy")
        let idleFolder = try sandbox.folder("idle")
        let busy = try sandbox.perl(afterListening: "1 while 1;", ports: [ServerSandbox.freePort()], in: busyFolder)
        let idle = try sandbox.netcat(port: ServerSandbox.freePort(), in: idleFolder)
        _ = try await sandbox.found(busy, inside: busyFolder)
        _ = try await sandbox.found(idle, inside: idleFolder)

        let scanner = ServerScanner()
        func read() async throws -> (busy: Double?, idle: Double?) {
            let servers = await scanner.scan(inside: [sandbox.base.path]).servers
            let first = try #require(servers.first { $0.identity.pid == busy.processIdentifier })
            let second = try #require(servers.first { $0.identity.pid == idle.processIdentifier })
            return (first.usage.cpu, second.usage.cpu)
        }

        func sample() throws -> (effort: Double, moment: ContinuousClock.Instant) {
            (try sandbox.processorSeconds(of: busy), .now)
        }
        func seconds(_ start: ContinuousClock.Instant, _ end: ContinuousClock.Instant) -> Double {
            (end - start) / .seconds(1)
        }

        let start = try sample()
        let first = try await read()
        #expect(first.busy == nil && first.idle == nil)
        let tooSoon = try await read()
        let started = try sample()
        if seconds(start.moment, started.moment) < 0.5 { #expect(tooSoon.busy == nil) }

        for _ in 0..<200 {
            let current = try sample()
            if current.effort - started.effort > 0.5, seconds(started.moment, current.moment) > 1.5 { break }
            try await Task.sleep(for: .milliseconds(100))
        }

        let end = try sample()
        try #require(end.effort - started.effort > 0.5)
        let second = try await read()
        let ended = try sample()
        let load = try #require(second.busy)
        let least = (end.effort - started.effort) / seconds(start.moment, ended.moment) * 100
        let most = (ended.effort - start.effort) / seconds(started.moment, end.moment) * 100
        #expect(load > least - 2 && load < most + 2)
        #expect(try #require(second.idle) < 5)

        let repeated = try await read()
        if seconds(end.moment, .now) < 0.5 { #expect(repeated.busy == load) }
    }
}
