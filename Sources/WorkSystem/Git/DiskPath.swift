import Foundation

enum DiskPath {
    static func resolved(_ path: String) -> String? {
        guard let found = realpath(path, nil) else { return nil }
        defer { free(found) }
        return String(cString: found)
    }

    static func information(_ path: String) -> stat? {
        var found = stat()
        return lstat(path, &found) == 0 ? found : nil
    }

    static func exists(_ path: String) -> Bool { information(path) != nil }

    static func isRealDirectory(_ path: String) -> Bool { information(path).map { $0.st_mode & S_IFMT == S_IFDIR } ?? false }

    static func isDirectory(_ path: String) -> Bool { resolved(path).map(isRealDirectory) ?? false }

    static func modified(_ path: String) -> Date? {
        information(path).map {
            Date(timeIntervalSince1970: TimeInterval($0.st_mtimespec.tv_sec) + TimeInterval($0.st_mtimespec.tv_nsec) / 1e9)
        }
    }

    static func parent(of path: String) -> String { (path as NSString).deletingLastPathComponent }

    static func name(of path: String) -> String { (path as NSString).lastPathComponent }

    static func text(_ path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func firstLine(_ path: String) -> String? {
        text(path)?.split(separator: "\n", maxSplits: 1).first.map(String.init)
    }

    static func offCooperativePool<Value: Sendable>(_ work: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async { continuation.resume(returning: work()) }
        }
    }
}

enum GitFolder {
    static func directory(of worktree: String, where allows: (String) -> Bool = { _ in true }) -> String? {
        let entry = worktree + "/.git"
        guard let resolved = DiskPath.resolved(entry), allows(resolved) else { return nil }
        if DiskPath.isRealDirectory(resolved) { return resolved }
        guard let line = DiskPath.firstLine(resolved), line.hasPrefix("gitdir: ") else { return nil }
        return DiskPath.resolved(absolute(String(line.dropFirst(8)), from: worktree)).flatMap { allows($0) ? $0 : nil }
    }

    static func common(of gitDirectory: String) -> String? {
        guard let line = DiskPath.firstLine(gitDirectory + "/commondir") else { return gitDirectory }
        return DiskPath.resolved(absolute(line, from: gitDirectory))
    }

    static func isStore(_ path: String) -> Bool {
        DiskPath.exists(path + "/HEAD") && DiskPath.isDirectory(path + "/objects") && DiskPath.exists(path + "/refs")
    }

    static func hasLinkedWorktrees(_ path: String) -> Bool {
        (try? FileManager.default.contentsOfDirectory(atPath: path + "/worktrees"))?.isEmpty == false
    }

    static func isLinked(_ gitDirectory: String) -> Bool { DiskPath.exists(gitDirectory + "/commondir") }

    static func isSubmodule(_ gitDirectory: String) -> Bool {
        guard let settings = DiskPath.text(gitDirectory + "/config") else { return true }
        return settings.split(separator: "\n").contains { $0.drop { $0 == " " || $0 == "\t" }.hasPrefix("worktree") }
    }

    static func name(of commonDirectory: String) -> String {
        let last = DiskPath.name(of: commonDirectory)
        if last.hasPrefix(".") { return DiskPath.name(of: DiskPath.parent(of: commonDirectory)) }
        return last.hasSuffix(".git") ? String(last.dropLast(4)) : last
    }

    static func operation(in gitDirectory: String) -> String? {
        ["rebase-merge", "rebase-apply", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "sequencer/todo", "BISECT_LOG"]
            .first { DiskPath.exists(gitDirectory + "/" + $0) }
    }

    private static func absolute(_ path: String, from base: String) -> String { path.hasPrefix("/") ? path : base + "/" + path }
}
