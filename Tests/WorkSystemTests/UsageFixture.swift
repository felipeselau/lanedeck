import Foundation

final class UsageFixture {
    static let session = "0a1b2c3d-0000-4000-8000-000000000001"

    let base = FileManager.default.temporaryDirectory.appendingPathComponent("usage-\(UUID().uuidString)")
    var projects: URL { base.appendingPathComponent("projects") }

    init() throws { try FileManager.default.createDirectory(at: projects, withIntermediateDirectories: true) }

    deinit { try? FileManager.default.removeItem(at: base) }

    func file(_ session: String = session, project: String = "-code-app") -> URL {
        projects.appendingPathComponent("\(project)/\(session).jsonl")
    }

    func subagent(_ name: String, of session: String = session) -> URL {
        projects.appendingPathComponent("-code-app/\(session)/subagents/\(name).jsonl")
    }

    func write(_ text: String, to file: URL) throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
    }

    func append(_ text: String, to file: URL) throws {
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    static func usage(_ input: Int, _ output: Int, read: Int = 0, write5m: Int = 0, write1h: Int = 0, more: String = "") -> String {
        """
        {"input_tokens":\(input),"output_tokens":\(output),"cache_read_input_tokens":\(read),\
        "cache_creation_input_tokens":\(write5m + write1h),"cache_creation":{"ephemeral_5m_input_tokens":\(write5m),\
        "ephemeral_1h_input_tokens":\(write1h)}\(more)}
        """
    }

    static func line(_ message: String, request: String = "req_1", model: String = "claude-opus-5-6", _ usage: String) -> String {
        """
        {"type":"assistant","sessionId":"\(session)","requestId":"\(request)","message":{"id":"\(message)","model":"\(model)",\
        "content":[{"type":"text","text":"invented \\"usage\\" text"}],"usage":\(usage)}}

        """
    }
}
