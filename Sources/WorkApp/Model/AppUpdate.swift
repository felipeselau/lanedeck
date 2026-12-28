import Foundation
import Observation
import WorkCore
import WorkSystem

@MainActor
@Observable
final class AppUpdate {
    let current: AppVersion?
    let page: URL?
    @ObservationIgnored private let preferences: Preferences
    @ObservationIgnored private let repository: GitHubSlug?
    @ObservationIgnored private let read: @Sendable (GitHubSlug) async -> ReleaseReader.Answer
    @ObservationIgnored private var isChecking = false

    init(
        preferences: Preferences, current: String = AppIdentity.version, repository: GitHubSlug? = AppIdentity.repository,
        read: @escaping @Sendable (GitHubSlug) async -> ReleaseReader.Answer = { await ReleaseReader().latest(of: $0) }
    ) {
        self.preferences = preferences
        self.current = AppVersion(current)
        self.repository = repository
        self.read = read
        page = repository.map { $0.url.appendingPathComponent("releases/latest") }
    }

    var newer: AppVersion? {
        guard preferences.checksForUpdates, let current, let latest = preferences.latestVersion.flatMap(AppVersion.init), latest > current else {
            return nil
        }
        return latest
    }

    var toShow: AppVersion? { newer?.text == preferences.dismissedVersion ? nil : newer }

    func dismiss() { preferences.dismissedVersion = newer?.text }

    func check(now: Date = .now) async {
        guard preferences.checksForUpdates, preferences.hasSeenWelcome, !isChecking, current != nil, let repository else { return }
        if let last = preferences.lastUpdateCheck, (0..<24 * 60 * 60).contains(now.timeIntervalSince(last)) { return }
        isChecking = true
        defer { isChecking = false }
        switch await read(repository) {
        case .latest(let version):
            preferences.lastUpdateCheck = now
            preferences.latestVersion = version.text
        case .nothing: preferences.lastUpdateCheck = now
        case .unreachable: break
        }
    }
}
