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
        if chosen.contains(where: { WorkList.contains(path, in: $0) }) { return true }
        if path.hasPrefix("/Volumes/") { return false }
        if includesPersonalFolders { return true }
        return !(Self.personal + ["Library/Mobile Documents"]).contains { WorkList.contains(path, in: home + "/" + $0) }
    }

    func repositories() -> [Repository] {
        var search = GitSearch(volume: DiskPath.information(home)?.st_dev)
        search.allows = allows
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

    public func deniedFolders() -> [String] {
        guard includesPersonalFolders else { return [] }
        return Self.personal.map { home + "/" + $0 }.filter {
            DiskPath.isRealDirectory($0) && (try? FileManager.default.contentsOfDirectory(atPath: $0)) == nil
        }
    }

    func repository(containing path: String) -> Repository? {
        var folder = path
        while folder != "/", folder != home, !folder.isEmpty, allows(folder) {
            if DiskPath.exists(folder + "/.git") { return GitSearch.store(of: folder, where: allows).map(GitSearch.repository) }
            folder = DiskPath.parent(of: folder)
        }
        return nil
    }
}

extension GitReader {
    public func deniedFolders(in search: RepositorySearch) async -> [String] {
        await DiskPath.offCooperativePool { search.deniedFolders() }
    }

    public func repositories(in search: RepositorySearch) async -> [Repository] {
        await DiskPath.offCooperativePool { search.repositories() }
    }

    public func repository(containing path: String, in search: RepositorySearch) async -> Repository? {
        await DiskPath.offCooperativePool { search.repository(containing: path) }
    }
}
