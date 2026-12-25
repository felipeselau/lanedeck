import Foundation

public struct TokenUsage: Hashable, Sendable {
    public var input: Int
    public var output: Int
    public var cacheRead: Int
    public var cacheWrite5m: Int
    public var cacheWrite1h: Int

    public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite5m: Int = 0, cacheWrite1h: Int = 0) {
        self.input = input
        self.output = output
        self.cacheRead = cacheRead
        self.cacheWrite5m = cacheWrite5m
        self.cacheWrite1h = cacheWrite1h
    }

    public var withoutCacheReads: Int { input + output + cacheWrite5m + cacheWrite1h }

    public static func + (left: Self, right: Self) -> Self {
        TokenUsage(
            input: left.input + right.input, output: left.output + right.output, cacheRead: left.cacheRead + right.cacheRead,
            cacheWrite5m: left.cacheWrite5m + right.cacheWrite5m, cacheWrite1h: left.cacheWrite1h + right.cacheWrite1h
        )
    }
}

public struct SessionUsage: Hashable, Sendable {
    public var tokens: TokenUsage
    public var estimatedDollars: Double?

    public init(tokens: TokenUsage, estimatedDollars: Double?) {
        self.tokens = tokens
        self.estimatedDollars = estimatedDollars
    }

    public static func total(_ parts: [SessionUsage]) -> SessionUsage? {
        guard var sum = parts.first else { return nil }
        for part in parts.dropFirst() {
            sum.tokens = sum.tokens + part.tokens
            sum.estimatedDollars = sum.estimatedDollars.flatMap { left in part.estimatedDollars.map { left + $0 } }
        }
        return sum
    }
}
