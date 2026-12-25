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
}
