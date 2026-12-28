import Foundation
import WorkCore

@MainActor
enum Feedback {
    static func page(
        repository: GitHubSlug? = AppIdentity.repository, version: String = AppIdentity.version,
        system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> URL? {
        guard let repository else { return nil }
        let macOS = [system.majorVersion, system.minorVersion, system.patchVersion].map(String.init).joined(separator: ".")
        let body = [
            L("What happened, or what would you like?"), "", "",
            L("This issue is public. Leave out private names, paths and code."), "",
            "\(AppIdentity.name) \(version)", "macOS \(macOS)",
        ].joined(separator: "\n")
        var parts = URLComponents(url: repository.url.appendingPathComponent("issues/new"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "body", value: body)]
        return parts?.url
    }
}
