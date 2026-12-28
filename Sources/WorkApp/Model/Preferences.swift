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
    var period: ActivityPeriod { didSet { store.set(period.rawValue, forKey: "period") } }
    var showsRepositoryPath: Bool { didSet { store.set(showsRepositoryPath, forKey: "showsRepositoryPath") } }
    var showsServerPath: Bool { didSet { store.set(showsServerPath, forKey: "showsServerPath") } }
    var showsServerService: Bool { didSet { store.set(showsServerService, forKey: "showsServerService") } }
    var showsServerRepository: Bool { didSet { store.set(showsServerRepository, forKey: "showsServerRepository") } }
    var showsAgentCost: Bool { didSet { store.set(showsAgentCost, forKey: "showsAgentCost") } }
    var showsAgentTokens: Bool { didSet { store.set(showsAgentTokens, forKey: "showsAgentTokens") } }
    var editor: String? { didSet { store.set(editor, forKey: "editor") } }
    var terminal: String? { didSet { store.set(terminal, forKey: "terminal") } }
    var alerts: Set<WorkAlert.Kind> { didSet { store.set(alerts.map(\.rawValue).sorted(), forKey: "alerts") } }
    var checksForUpdates: Bool { didSet { store.set(checksForUpdates, forKey: "checksForUpdates") } }
    var latestVersion: String? { didSet { store.set(latestVersion, forKey: "latestVersion") } }
    var dismissedVersion: String? { didSet { store.set(dismissedVersion, forKey: "dismissedVersion") } }
    @ObservationIgnored private let store: UserDefaults

    init(store: UserDefaults = .standard) {
        self.store = store
        roots = (store.stringArray(forKey: "roots") ?? []).map { URL(fileURLWithPath: $0, isDirectory: true) }
        hidden = store.stringArray(forKey: "hidden") ?? []
        includesPersonalFolders = store.bool(forKey: "includesPersonalFolders")
        offersPersonalFolders = store.object(forKey: "offersPersonalFolders") as? Bool ?? true
        func flag(_ key: String, _ usual: Bool) -> Bool { store.object(forKey: key) as? Bool ?? usual }
        period = store.string(forKey: "period").flatMap(ActivityPeriod.init) ?? .sevenDays
        showsRepositoryPath = flag("showsRepositoryPath", false)
        showsServerPath = flag("showsServerPath", false)
        showsServerService = flag("showsServerService", true)
        showsServerRepository = flag("showsServerRepository", true)
        showsAgentCost = flag("showsAgentCost", true)
        showsAgentTokens = flag("showsAgentTokens", false)
        alerts = Set((store.stringArray(forKey: "alerts") ?? []).compactMap(WorkAlert.Kind.init))
        checksForUpdates = flag("checksForUpdates", true)
        latestVersion = store.string(forKey: "latestVersion")
        dismissedVersion = store.string(forKey: "dismissedVersion")
        editor = store.string(forKey: "editor")
        terminal = store.string(forKey: "terminal")
    }

    var hasOpened: Bool {
        get { store.bool(forKey: "hasOpened") }
        set { store.set(newValue, forKey: "hasOpened") }
    }

    var hasSeenWelcome: Bool {
        get { store.bool(forKey: "hasSeenWelcome") }
        set { store.set(newValue, forKey: "hasSeenWelcome") }
    }

    var lastUpdateCheck: Date? {
        get { store.object(forKey: "lastUpdateCheck") as? Date }
        set { store.set(newValue, forKey: "lastUpdateCheck") }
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
