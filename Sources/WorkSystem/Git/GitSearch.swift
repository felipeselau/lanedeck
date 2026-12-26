import Foundation
import WorkCore

struct GitSearch {
    private static let depth = 5
    private static let skipped: Set<String> = [
        "node_modules", "Library", "Pods", "build", "DerivedData", "vendor", "Caches", "Cache", "caches", "cache",
    ]

    var volume: dev_t?
    var allows: (String) -> Bool = { _ in true }
    var found: Set<String> = []
    private var visited: [String: Int] = [:]

    init(volume: dev_t? = nil) { self.volume = volume }

    var repositories: [Repository] { found.sorted().map(Self.repository) }

    static func repository(_ store: String) -> Repository { Repository(commonDirectory: store, name: GitFolder.name(of: store)) }

    static func repositories(in roots: [String]) -> [Repository] {
        var search = GitSearch()
        for root in Set(roots.compactMap(DiskPath.resolved)).sorted() {
            search.visit(root, remaining: depth)
        }
        return search.repositories
    }

    mutating func visit(_ folder: String, remaining: Int) {
        if let earlier = visited[folder], earlier >= remaining { return }
        visited[folder] = remaining
        if DiskPath.exists(folder + "/.git") {
            if let store = Self.store(of: folder, where: allows) { found.insert(store) }
            return
        }
        if GitFolder.isStore(folder) {
            if GitFolder.hasLinkedWorktrees(folder) { found.insert(folder) }
            return
        }
        guard remaining > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
        for name in names { visitChild(name, of: folder, remaining: remaining - 1) }
    }

    mutating func visitChild(_ name: String, of folder: String, remaining: Int) {
        guard !name.hasPrefix("."), !Self.skipped.contains(name), !name.lowercased().hasSuffix(".app") else { return }
        let child = folder == "/" ? "/" + name : folder + "/" + name
        guard let information = DiskPath.information(child), information.st_mode & S_IFMT == S_IFDIR,
              volume == nil || volume == information.st_dev else { return }
        visit(child, remaining: remaining)
    }

    static func store(of folder: String, where allows: (String) -> Bool = { _ in true }) -> String? {
        guard let directory = GitFolder.directory(of: folder, where: allows), let common = GitFolder.common(of: directory), allows(common),
              GitFolder.isStore(common) else { return nil }
        if GitFolder.isLinked(directory) || directory == DiskPath.resolved(folder + "/.git") { return common }
        return !GitFolder.isSubmodule(directory) && GitFolder.hasLinkedWorktrees(directory) ? common : nil
    }
}
