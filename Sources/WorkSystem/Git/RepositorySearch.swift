import Foundation
import WorkCore

public struct RepositorySearch: Sendable {
    public var home: String
    public var includesPersonalFolders: Bool
    public var chosen: [String]
    public var known: [String]

    private static let personal = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents/com~apple~CloudDocs"]
    private static let media: Set<String> = ["Applications", "Movies", "Music", "Pictures", "Public"]
    private static let depth = 6

    public init(home: String = NSHomeDirectory(), includesPersonalFolders: Bool = false, chosen: [String] = [], known: [String] = []) {
        self.home = DiskPath.resolved(home) ?? home
        self.includesPersonalFolders = includesPersonalFolders
        self.chosen = chosen
        self.known = known
    }

    public func allows(_ path: String) -> Bool {
        if includesPersonalFolders || chosen.contains(where: { WorkList.contains(path, in: $0) }) { return true }
        return !(Self.personal + ["Library/Mobile Documents"]).contains { WorkList.contains(path, in: home + "/" + $0) }
    }

    func repositories() -> [Repository] {
        var search = GitSearch(volume: DiskPath.information(home)?.st_dev)
        let outside = Self.media.union(Self.personal)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [] where !outside.contains(name) {
            search.visitChild(name, of: home, remaining: Self.depth)
        }
        if includesPersonalFolders {
            for name in Self.personal { search.visit(home + "/" + name, remaining: Self.depth) }
        }
        search.volume = nil
        for root in Set(chosen.compactMap(DiskPath.resolved)).sorted() { search.visit(root, remaining: Self.depth - 1) }
        for store in known where allows(store) && GitFolder.isStore(store) { search.found.insert(store) }
        return search.repositories
    }

    func repository(containing path: String) -> Repository? {
        var folder = path
        while folder != "/", folder != home, !folder.isEmpty, allows(folder) {
            if DiskPath.exists(folder + "/.git") { return GitSearch.store(of: folder).map(GitSearch.repository) }
            folder = DiskPath.parent(of: folder)
        }
        return nil
    }
}

extension GitReader {
    public func repositories(in search: RepositorySearch) async -> [Repository] {
        await DiskPath.offCooperativePool { search.repositories() }
    }

    public func repository(containing path: String, in search: RepositorySearch) async -> Repository? {
        await DiskPath.offCooperativePool { search.repository(containing: path) }
    }
}
