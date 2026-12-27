import Foundation

enum FolderWalk {
    private static let generated: Set<String> = [
        "node_modules", ".build", "Pods", "vendor", "target", ".venv", "DerivedData",
    ]

    static func nestedRepositories(in root: String) throws -> [String] {
        var found: Set<String> = []
        let own = root + "/.git"
        try walk(root, deadline: Date().addingTimeInterval(30), limit: 3_000_000) { path, kind in
            if path == own { return .skip }
            let name = DiskPath.name(of: path)
            if name.lowercased() == ".git" {
                found.insert(DiskPath.parent(of: path))
                return .skip
            }
            guard kind == S_IFDIR, path != root else { return .enter }
            if generated.contains(name) { return .skip }
            if GitFolder.isStore(path) {
                found.insert(path)
                return .skip
            }
            return .enter
        }
        return found.sorted()
    }

    static func unremovable(in root: String) throws -> String? {
        let parent = DiskPath.parent(of: root)
        guard access(parent, W_OK | X_OK) == 0 else { return parent }
        var found: String?
        try walk(root, deadline: Date().addingTimeInterval(30), limit: 3_000_000) { path, kind in
            guard found == nil else { return .skip }
            let flags = DiskPath.information(path)?.st_flags ?? 0
            let isFixed = flags & UInt32(UF_IMMUTABLE | UF_APPEND | SF_IMMUTABLE | SF_APPEND) != 0
            if isFixed || (kind == S_IFDIR && access(path, R_OK | W_OK | X_OK) != 0) { found = path }
            return .enter
        }
        return found
    }

    static func size(of path: String, deadline: Date) -> UInt64? {
        var total: UInt64 = 0
        do {
            try walk(path, deadline: min(deadline, Date().addingTimeInterval(3)), limit: 500_000) { item, kind in
                if kind == S_IFREG, let size = DiskPath.information(item)?.st_size { total += UInt64(max(0, size)) }
                return .enter
            }
        } catch { return nil }
        return total
    }

    private enum Move { case enter, skip }

    private static func walk(
        _ root: String, deadline: Date, limit: Int, visit: (String, mode_t) -> Move
    ) throws {
        guard let start = strdup(root) else { throw GitProblem.unreadable("folder") }
        defer { free(start) }
        var arguments: [UnsafeMutablePointer<CChar>?] = [start, nil]
        guard let stream = fts_open(&arguments, FTS_PHYSICAL | FTS_NOCHDIR, nil) else { throw GitProblem.unreadable("folder") }
        defer { fts_close(stream) }
        var count = 0
        errno = 0
        while let entry = fts_read(stream) {
            let kind = Int32(entry.pointee.fts_info)
            if kind == FTS_DP { continue }
            guard kind != FTS_DNR, kind != FTS_ERR, kind != FTS_NS, kind != FTS_DC else { throw GitProblem.unreadable("folder") }
            count += 1
            if count > limit || (count % 256 == 0 && Date() > deadline) { throw GitProblem.unreadable("folder") }
            let mode = entry.pointee.fts_statp.pointee.st_mode & S_IFMT
            if visit(String(cString: entry.pointee.fts_path), mode) == .skip { fts_set(stream, entry, FTS_SKIP) }
            errno = 0
        }
        guard errno == 0 else { throw GitProblem.unreadable("folder") }
    }
}
