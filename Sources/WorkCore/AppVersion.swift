import Foundation

public struct AppVersion: Hashable, Comparable, Sendable {
    public let parts: [Int]

    public init?(_ text: String) {
        let plain = text.hasPrefix("v") ? text.dropFirst() : text[...]
        let pieces = plain.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...4).contains(pieces.count), pieces.allSatisfy({ (1...6).contains($0.count) && $0.allSatisfy { $0.isASCII && $0.isNumber } }) else {
            return nil
        }
        var parts = pieces.compactMap { Int($0) }
        while parts.count < 3 { parts.append(0) }
        if parts.count == 4, parts[3] == 0 { parts.removeLast() }
        self.parts = parts
    }

    public var text: String { parts.map(String.init).joined(separator: ".") }

    public static func < (left: Self, right: Self) -> Bool { left.parts.lexicographicallyPrecedes(right.parts) }
}
