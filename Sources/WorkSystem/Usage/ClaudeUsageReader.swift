import Foundation
import WorkCore

public actor ClaudeUsageReader {
    private let projects: URL
    private var sessions: [String: Session] = [:]

    public init(projects: URL? = nil) {
        self.projects = projects ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
    }

    public func usage(ofSession id: String) -> SessionUsage? {
        guard Self.isIdentifier(id), let paths = try? files(ofSession: id), !paths.isEmpty else {
            sessions[id] = nil
            return nil
        }
        var session = sessions[id] ?? Session()
        defer { sessions[id] = session }
        var changed = Set(session.files.keys) != paths
        session.files = session.files.filter { paths.contains($0.key) }
        for path in paths {
            do {
                if try session.files[path, default: UsageFile()].update(from: path) { changed = true }
            } catch {
                session.files = [:]
                return nil
            }
        }
        if changed { session.total = Self.total(of: session.files.values) }
        return session.total
    }

    private struct Session {
        var files: [URL: UsageFile] = [:]
        var total: SessionUsage?
    }

    private static func total(of files: some Sequence<UsageFile>) -> SessionUsage? {
        let responses = files.reduce(into: [:]) { $0.merge($1.responses, uniquingKeysWith: UsageResponse.larger) }
        return SessionUsage.total(responses.values.map(\.usage))
    }

    private static func isIdentifier(_ id: String) -> Bool {
        !id.isEmpty && id.utf8.allSatisfy { (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) || $0 == 45 }
    }

    private func files(ofSession id: String) throws -> Set<URL> {
        let manager = FileManager.default
        var found: Set<URL> = []
        for folder in try manager.contentsOfDirectory(at: projects, includingPropertiesForKeys: nil) {
            let session = folder.appendingPathComponent("\(id).jsonl")
            guard manager.fileExists(atPath: session.path) else { continue }
            found.insert(session)
            found.formUnion(try subagentFiles(in: folder.appendingPathComponent("\(id)/subagents")))
        }
        return found
    }

    private func subagentFiles(in folder: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        var problem: (any Error)?
        let everything = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) { _, error in
            problem = error
            return false
        }
        let files = everything?.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" } ?? []
        if let problem { throw problem }
        return files
    }
}
