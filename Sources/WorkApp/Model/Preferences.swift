import Foundation
import Observation
import WorkCore
import WorkSystem

@MainActor
@Observable
final class Preferences {
    private(set) var roots: [URL]
    private(set) var hidden: [String]
    var includesPersonalFolders: Bool { didSet { store.set(includesPersonalFolders, forKey: "includesPersonalFolders") } }
    var offersPersonalFolders: Bool { didSet { store.set(offersPersonalFolders, forKey: "offersPersonalFolders") } }
    var editor: String? { didSet { store.set(editor, forKey: "editor") } }
    var terminal: String? { didSet { store.set(terminal, forKey: "terminal") } }
    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        roots = (store.stringArray(forKey: "roots") ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
        hidden = store.stringArray(forKey: "hidden") ?? []
        includesPersonalFolders = store.bool(forKey: "includesPersonalFolders")
        offersPersonalFolders = store.object(forKey: "offersPersonalFolders") as? Bool ?? true
        editor = store.string(forKey: "editor")
        terminal = store.string(forKey: "terminal")
    }

    var known: [String] {
        get { store.stringArray(forKey: "repositories") ?? [] }
        set { if newValue != known { store.set(newValue, forKey: "repositories") } }
    }

    var search: RepositorySearch {
        RepositorySearch(
            includesPersonalFolders: includesPersonalFolders, chosen: roots.map { $0.resolvingSymlinksInPath().path }, known: known
        )
    }

    func addRoots(_ added: [URL]) {
        for url in added.map(\.standardizedFileURL) where !roots.contains(where: { $0.path == url.path }) { roots.append(url) }
        saveRoots()
    }

    func removeRoot(_ url: URL) {
        roots.removeAll { $0 == url }
        known = []
        saveRoots()
    }

    func hide(_ repository: Repository) {
        guard !hidden.contains(repository.id) else { return }
        hidden.append(repository.id)
        store.set(hidden, forKey: "hidden")
    }

    func unhide(_ id: String) {
        hidden.removeAll { $0 == id }
        store.set(hidden, forKey: "hidden")
    }

    private func saveRoots() { store.set(roots.map(\.path), forKey: "roots") }
}
