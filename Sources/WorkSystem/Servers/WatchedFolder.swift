import Darwin
import Foundation

struct WatchedFolder: Sendable {
    let path: String
    private let prefix: String

    init(_ given: String) {
        path = Self.resolved(given)
        prefix = path.hasSuffix("/") ? path : path + "/"
    }

    func contains(_ other: String) -> Bool { other == path || other.hasPrefix(prefix) }

    static func resolved(_ given: String) -> String {
        guard let real = realpath(given, nil) else { return given }
        defer { free(real) }
        return String(cString: real)
    }
}
