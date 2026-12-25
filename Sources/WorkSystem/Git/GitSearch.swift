import Foundation
import WorkCore

enum GitSearch {
    private static let depth = 5
    private static let skipped: Set<String> = ["node_modules", "Library", "Pods", "build", "DerivedData", "vendor"]

    static func repositories(in roots: [String]) -> [Repository] {
        var found: Set<String> = []
        var visited: [String: Int] = [:]
        for root in Set(roots.compactMap(DiskPath.resolved)).sorted() {
            visit(root, remaining: depth, found: &found, visited: &visited)
        }
        return found.sorted().map { Repository(commonDirectory: $0, name: GitFolder.name(of: $0)) }
    }

    private static func visit(_ folder: String, remaining: Int, found: inout Set<String>, visited: inout [String: Int]) {
        if let earlier = visited[folder], earlier >= remaining { return }
        visited[folder] = remaining
        if DiskPath.exists(folder + "/.git") {
            if let store = store(of: folder) { found.insert(store) }
            return
        }
        if GitFolder.isStore(folder) {
            if GitFolder.hasLinkedWorktrees(folder) { found.insert(folder) }
            return
        }
        guard remaining > 0, let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return }
        for name in names where !name.hasPrefix(".") && !skipped.contains(name) && !name.lowercased().hasSuffix(".app") {
            let child = folder == "/" ? "/" + name : folder + "/" + name
            if DiskPath.isRealDirectory(child) { visit(child, remaining: remaining - 1, found: &found, visited: &visited) }
        }
    }

    private static func store(of folder: String) -> String? {
        guard let directory = GitFolder.directory(of: folder), let common = GitFolder.common(of: directory),
              GitFolder.isStore(common) else { return nil }
        if GitFolder.isLinked(directory) || directory == DiskPath.resolved(folder + "/.git") { return common }
        return !GitFolder.isSubmodule(directory) && GitFolder.hasLinkedWorktrees(directory) ? common : nil
    }
}
