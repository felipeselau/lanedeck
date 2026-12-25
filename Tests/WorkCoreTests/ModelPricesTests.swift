import Testing
@testable import WorkCore

@Suite struct ModelPricesTests {
    private func near(_ value: Double?, _ expected: Double) -> Bool { value.map { abs($0 - expected) < 1e-9 } ?? false }

    @Test func eachKindOfTokenHasItsOwnPrice() {
        let tokens = TokenUsage(input: 1_000, output: 2_000, cacheRead: 100_000, cacheWrite5m: 10_000, cacheWrite1h: 20_000)
        #expect(near(ModelPrices.dollars(for: tokens, model: "claude-opus-5-6"), 0.274))
        #expect(near(ModelPrices.dollars(for: tokens, model: "claude-sonnet-4-6"), 0.2205))
    }

    @Test func aDatedModelHasThePriceOfItsName() {
        let tokens = TokenUsage(input: 1_000_000, output: 1_000_000)
        #expect(near(ModelPrices.dollars(for: tokens, model: "claude-haiku-4-5-20251001"), 6))
        #expect(near(ModelPrices.dollars(for: tokens, model: "claude-opus-4-20250514"), 90))
    }

    @Test(arguments: ["claude-opus-9", "claude-opus-5-6-preview", "claude-opus-5-6-2025", "gpt-5", ""])
    func anUnknownModelHasNoPrice(model: String) {
        #expect(ModelPrices.dollars(for: TokenUsage(input: 1), model: model) == nil)
    }

    @Test func aLongPromptPaysTheHigherTierOnlyWhereThereIsOne() {
        #expect(near(ModelPrices.dollars(for: TokenUsage(input: 40_000, output: 1_000, cacheRead: 60_000), model: "claude-haiku-5-5"), 0.0051))
        #expect(near(ModelPrices.dollars(for: TokenUsage(input: 40_000, output: 1_000, cacheRead: 60_001), model: "claude-haiku-5-5"), 0.02550005))
        #expect(near(ModelPrices.dollars(for: TokenUsage(input: 900_000), model: "claude-opus-5-6"), 3.6))
    }

    @Test func fastModeAndProcessingInTheUnitedStatesCostMore() {
        let tokens = TokenUsage(input: 1_000_000, output: 100_000)
        #expect(near(ModelPrices.dollars(for: tokens, model: "claude-opus-5-6", fast: true), 12))
        #expect(near(ModelPrices.dollars(for: tokens, model: "claude-opus-5-6", inUnitedStates: true), 6.6))
        #expect(ModelPrices.dollars(for: tokens, model: "claude-sonnet-5-6", fast: true) == nil)
    }
}
