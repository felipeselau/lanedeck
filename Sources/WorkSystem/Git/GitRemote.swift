import Foundation
import WorkCore

struct GitRemote: Sendable {
    var name: String
    var github: GitHubSlug?

    static func parse(_ output: Data) -> [GitRemote] {
        output.lines.compactMap { line in
            guard let tab = line.firstIndex(of: "\t"), let end = line.range(of: " (fetch)", options: .backwards) else { return nil }
            let start = line.index(after: tab)
            guard start <= end.lowerBound else { return nil }
            return GitRemote(name: String(line[..<tab]), github: slug(String(line[start..<end.lowerBound])))
        }
    }

    static func preferred(_ remotes: [GitRemote]) -> GitRemote? {
        remotes.first { $0.name == "origin" } ?? (remotes.count == 1 ? remotes.first : nil)
    }

    private static func slug(_ address: String) -> GitHubSlug? {
        let authority: Substring
        let path: Substring
        if let scheme = address.range(of: "://") {
            guard ["https", "http", "ssh", "git"].contains(address[..<scheme.lowerBound].lowercased()) else { return nil }
            let rest = address[scheme.upperBound...]
            guard let slash = rest.firstIndex(of: "/") else { return nil }
            authority = rest[..<slash]
            path = rest[rest.index(after: slash)...]
        } else {
            guard let colon = address.firstIndex(of: ":") else { return nil }
            authority = address[..<colon]
            path = address[address.index(after: colon)...]
        }
        let host = authority.split(separator: "@", omittingEmptySubsequences: false).last ?? ""
        let hostName = host.split(separator: ":", omittingEmptySubsequences: false).first?.lowercased() ?? ""
        guard ["github.com", "www.github.com", "ssh.github.com"].contains(hostName) else { return nil }
        let parts = path.split(separator: "/")
        guard parts.count == 2 else { return nil }
        let name = parts[1].hasSuffix(".git") ? parts[1].dropLast(4) : parts[1]
        guard isValid(parts[0]), isValid(name) else { return nil }
        return GitHubSlug(owner: String(parts[0]), name: String(name))
    }

    private static func isValid(_ part: Substring) -> Bool {
        !part.isEmpty && part != "." && part != ".."
            && part.utf8.allSatisfy { byte in
                (48...57).contains(byte) || (65...90).contains(byte) || (97...122).contains(byte) || [45, 46, 95].contains(byte)
            }
    }
}
