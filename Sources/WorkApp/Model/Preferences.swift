import Foundation
import Observation

@MainActor
@Observable
final class Preferences {
    private(set) var roots: [URL]
    var editor: String? { didSet { store.set(editor, forKey: "editor") } }
    var terminal: String? { didSet { store.set(terminal, forKey: "terminal") } }
    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        roots = (store.stringArray(forKey: "roots") ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
        editor = store.string(forKey: "editor")
        terminal = store.string(forKey: "terminal")
    }

    func addRoots(_ added: [URL]) {
        for url in added.map(\.standardizedFileURL) where !roots.contains(where: { $0.path == url.path }) { roots.append(url) }
        save()
    }

    func removeRoot(_ url: URL) {
        roots.removeAll { $0 == url }
        save()
    }

    private func save() { store.set(roots.map(\.path), forKey: "roots") }
}
