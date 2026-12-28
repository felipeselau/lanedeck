import Foundation
import WorkCore

public struct ReleaseReader: Sendable {
    public enum Answer: Equatable, Sendable { case latest(AppVersion), nothing, unreachable }

    public typealias Load = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    private let load: Load

    public init(load: Load? = nil) {
        self.load = load ?? { request in
            let settings = URLSessionConfiguration.ephemeral
            settings.httpShouldSetCookies = false
            settings.urlCache = nil
            settings.timeoutIntervalForResource = 30
            let session = URLSession(configuration: settings)
            defer { session.finishTasksAndInvalidate() }
            return try await session.data(for: request)
        }
    }

    public static func request(for repository: GitHubSlug) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository.owner)/\(repository.name)/releases/latest")!)
        request.timeoutInterval = 20
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        request.setValue(repository.name, forHTTPHeaderField: "User-Agent")
        return request
    }

    public func latest(of repository: GitHubSlug) async -> Answer {
        do {
            let (data, response) = try await load(Self.request(for: repository))
            guard (response as? HTTPURLResponse)?.statusCode == 200, let version = Self.version(in: data) else { return .nothing }
            return .latest(version)
        } catch let error as URLError where Self.neverSent.contains(error.code) {
            return .unreachable
        } catch {
            return .nothing
        }
    }

    private static let neverSent: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .dataNotAllowed, .internationalRoamingOff,
    ]

    private static func version(in data: Data) -> AppVersion? {
        struct Release: Decodable {
            var tag_name: String
            var draft: Bool?
            var prerelease: Bool?
        }
        guard let release = try? JSONDecoder().decode(Release.self, from: data), release.draft != true, release.prerelease != true else { return nil }
        return AppVersion(release.tag_name)
    }
}
