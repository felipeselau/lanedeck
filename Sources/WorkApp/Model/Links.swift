import Foundation
import WorkCore

extension WorkItem {
    enum GitHubLink: Equatable {
        case pullRequest(Int, URL)
        case newPullRequest(URL)
        case branch(URL)

        var url: URL {
            switch self {
            case .pullRequest(_, let url), .newPullRequest(let url), .branch(let url): url
            }
        }
    }

    var gitHubLink: GitHubLink? {
        if let pullRequest { return .pullRequest(pullRequest.number, pullRequest.url) }
        guard let github, let name = branch.name, branch.hasRemoteBranch else { return nil }
        if nextStep == .openPullRequest, let defaultBranch {
            return address(github, "compare/\(escaped(defaultBranch))...\(escaped(name))", query: "expand=1").map { .newPullRequest($0) }
        }
        return address(github, "tree/\(escaped(name))").map { .branch($0) }
    }

    private func address(_ slug: GitHubSlug, _ path: String, query: String? = nil) -> URL? {
        URL(string: "\(slug.url.absoluteString)/\(path)\(query.map { "?\($0)" } ?? "")")
    }

    private func escaped(_ name: String) -> String {
        var allowed = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\u{0}"..."\u{7F}"))
        allowed.insert(charactersIn: "-._~/")
        return name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name
    }
}

extension LocalServer {
    func address(port: Int) -> URL? { URL(string: "http://localhost:\(port)") }
}
