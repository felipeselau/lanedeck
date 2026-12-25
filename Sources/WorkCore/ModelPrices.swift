import Foundation

public struct ModelPrices: Hashable, Sendable {
    public static let checkedOn = "2026-12-25"
    public static let source = "https://platform.claude.com/docs/en/about-claude/pricing"
    public static let dollarsPerWebSearch = 0.01

    let input: Double
    let output: Double
    let cacheRead: Double
    let cacheWrite5m: Double
    let cacheWrite1h: Double

    public static func dollars(for tokens: TokenUsage, model: String, fast: Bool = false, inUnitedStates: Bool = false) -> Double? {
        let name = withoutDate(model)
        let prompt = tokens.input + tokens.cacheRead + tokens.cacheWrite5m + tokens.cacheWrite1h
        let long = longPrompt[name].flatMap { prompt > $0.above ? $0.prices : nil }
        guard let prices = long ?? standard[name], !fast || twiceThePriceWhenFast.contains(name) else { return nil }
        return prices.dollars(for: tokens) * (fast ? 2 : 1) * (inUnitedStates ? 1.1 : 1)
    }

    private func dollars(for tokens: TokenUsage) -> Double {
        let millionths = Double(tokens.input) * input + Double(tokens.output) * output + Double(tokens.cacheRead) * cacheRead
            + Double(tokens.cacheWrite5m) * cacheWrite5m + Double(tokens.cacheWrite1h) * cacheWrite1h
        return millionths / 1_000_000
    }

    private static func withoutDate(_ model: String) -> String {
        guard let dash = model.lastIndex(of: "-") else { return model }
        let suffix = model[model.index(after: dash)...].utf8
        return suffix.count == 8 && suffix.allSatisfy { (48...57).contains($0) } ? String(model[..<dash]) : model
    }

    private static let fable52 = ModelPrices(input: 8, output: 40, cacheRead: 0.20, cacheWrite5m: 10, cacheWrite1h: 16)
    private static let fable51 = ModelPrices(input: 10, output: 50, cacheRead: 0.25, cacheWrite5m: 12.50, cacheWrite1h: 20)
    private static let fable5 = ModelPrices(input: 10, output: 50, cacheRead: 1, cacheWrite5m: 12.50, cacheWrite1h: 20)
    private static let opus55 = ModelPrices(input: 4, output: 20, cacheRead: 0.20, cacheWrite5m: 5, cacheWrite1h: 8)
    private static let opus45 = ModelPrices(input: 5, output: 25, cacheRead: 0.50, cacheWrite5m: 6.25, cacheWrite1h: 10)
    private static let opus4 = ModelPrices(input: 15, output: 75, cacheRead: 1.50, cacheWrite5m: 18.75, cacheWrite1h: 30)
    private static let sonnet55 = ModelPrices(input: 2, output: 10, cacheRead: 0.10, cacheWrite5m: 2.50, cacheWrite1h: 4)
    private static let sonnet5 = ModelPrices(input: 2, output: 10, cacheRead: 0.20, cacheWrite5m: 2.50, cacheWrite1h: 4)
    private static let sonnet4 = ModelPrices(input: 3, output: 15, cacheRead: 0.30, cacheWrite5m: 3.75, cacheWrite1h: 6)
    private static let haiku55 = ModelPrices(input: 0.10, output: 0.50, cacheRead: 0.01, cacheWrite5m: 0.125, cacheWrite1h: 0.20)
    private static let haiku55Long = ModelPrices(input: 0.50, output: 2.50, cacheRead: 0.05, cacheWrite5m: 0.625, cacheWrite1h: 1)
    private static let haiku45 = ModelPrices(input: 1, output: 5, cacheRead: 0.10, cacheWrite5m: 1.25, cacheWrite1h: 2)

    private static let standard: [String: ModelPrices] = [
        "claude-fable-5-2": fable52, "claude-mythos-5-2": fable52,
        "claude-fable-5-1": fable51, "claude-mythos-5-1": fable51,
        "claude-fable-5": fable5, "claude-mythos-5": fable5,
        "claude-opus-5-6": opus55, "claude-opus-5-5": opus55,
        "claude-opus-5": opus45, "claude-opus-4-8": opus45, "claude-opus-4-7": opus45, "claude-opus-4-6": opus45, "claude-opus-4-5": opus45,
        "claude-opus-4-1": opus4, "claude-opus-4": opus4,
        "claude-sonnet-5-6": sonnet55, "claude-sonnet-5-5": sonnet55,
        "claude-sonnet-5": sonnet5,
        "claude-sonnet-4-6": sonnet4, "claude-sonnet-4-5": sonnet4, "claude-sonnet-4": sonnet4,
        "claude-haiku-5-5": haiku55, "claude-haiku-4-5": haiku45,
    ]

    private static let longPrompt: [String: (above: Int, prices: ModelPrices)] = ["claude-haiku-5-5": (100_000, haiku55Long)]

    private static let twiceThePriceWhenFast: Set = [
        "claude-fable-5-2", "claude-mythos-5-2", "claude-opus-5-6", "claude-opus-5-5", "claude-opus-5",
    ]
}
