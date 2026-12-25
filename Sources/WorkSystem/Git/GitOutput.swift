import Foundation

struct WorktreeEntry: Sendable {
    var path = ""
    var head = ""
    var branch: String?
    var isMain = false
    var isBare = false
    var isDetached = false
    var isLocked = false
    var isPrunable = false

    static func parse(_ output: Data) -> [WorktreeEntry] {
        var entries: [WorktreeEntry] = []
        for field in output.fields {
            let parts = field.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            let value = parts.count > 1 ? String(parts[1]) : ""
            if parts.first == "worktree" {
                entries.append(WorktreeEntry(path: DiskPath.resolved(value) ?? value, isMain: entries.isEmpty))
                continue
            }
            guard let last = entries.indices.last, let key = parts.first else { continue }
            switch key {
            case "HEAD": entries[last].head = value.allSatisfy { $0 == "0" } ? "" : value
            case "branch": entries[last].branch = value.hasPrefix(GitRef.heads) ? String(value.dropFirst(GitRef.heads.count)) : value
            case "bare": entries[last].isBare = true
            case "detached": entries[last].isDetached = true
            case "locked": entries[last].isLocked = true
            case "prunable": entries[last].isPrunable = true
            default: break
            }
        }
        return entries
    }
}

struct GitRef: Sendable {
    static let heads = "refs/heads/"
    static let remotes = "refs/remotes/"
    static let format = "--format=" + [
        "%(refname)", "%(objectname)", "%(committerdate:unix)", "%(symref)", "%(upstream)", "%(upstream:track,nobracket)",
        "%(contents:subject)",
    ].map { $0 + "%00" }.joined()

    var fullName: String
    var head: String
    var date: Date
    var target: String
    var upstream: String
    var ahead = 0
    var behind = 0
    var subject: String

    var name: String { String(fullName.dropFirst(Self.heads.count)) }

    static func parse(_ output: Data) -> [GitRef] {
        let fields = output.fields
        return stride(from: 0, to: fields.count - 6, by: 7).map { start in
            let track = fields[start + 5]
            var ref = GitRef(
                fullName: fields[start].trimmingCharacters(in: .newlines), head: fields[start + 1],
                date: TimeInterval(fields[start + 2]).map(Date.init(timeIntervalSince1970:)) ?? .distantPast,
                target: fields[start + 3], upstream: track == "gone" ? "" : fields[start + 4], subject: fields[start + 6]
            )
            for part in track.components(separatedBy: ", ") {
                if part.hasPrefix("ahead ") { ref.ahead = Int(part.dropFirst(6)) ?? 0 }
                if part.hasPrefix("behind ") { ref.behind = Int(part.dropFirst(7)) ?? 0 }
            }
            return ref
        }
    }
}

struct StatusReading: Sendable {
    var changed: [String] = []
    var conflicted: [String] = []
    var untracked: [String] = []
    var ignored: [String] = []

    static func parse(_ output: Data) throws -> StatusReading {
        var reading = StatusReading()
        var fields = output.fields.makeIterator()
        while let field = fields.next() {
            switch field.first {
            case "1": reading.changed.append(try path(in: field, after: 8))
            case "2":
                reading.changed.append(try path(in: field, after: 9))
                _ = fields.next()
            case "u": reading.conflicted.append(try path(in: field, after: 10))
            case "?": reading.untracked.append(try path(in: field, after: 1))
            case "!": reading.ignored.append(try path(in: field, after: 1))
            case "#": continue
            default: throw GitProblem.unreadable("status")
            }
        }
        return reading
    }

    private static func path(in field: String, after count: Int) throws -> String {
        let parts = field.split(separator: " ", maxSplits: count, omittingEmptySubsequences: false)
        guard parts.count == count + 1 else { throw GitProblem.unreadable("status") }
        return String(parts[count])
    }
}

struct IndexEntry: Sendable {
    var isHidden: Bool
    var mode: String
    var object: String
    var path: String

    static func parse(_ output: Data) throws -> [IndexEntry] {
        try output.fields.map { field in
            guard let tab = field.firstIndex(of: "\t") else { throw GitProblem.unreadable("ls-files") }
            let parts = field[..<tab].split(separator: " ")
            guard parts.count == 4, let tag = parts[0].first else { throw GitProblem.unreadable("ls-files") }
            return IndexEntry(
                isHidden: tag.isLowercase || tag == "S", mode: String(parts[1]), object: String(parts[2]),
                path: String(field[field.index(after: tab)...])
            )
        }
    }
}
