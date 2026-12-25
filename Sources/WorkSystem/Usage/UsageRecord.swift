import Foundation
import WorkCore

struct UsageRecord: Decodable {
    struct Message: Decodable {
        var id: String?
        var model: String?
        var usage: Usage?
    }

    struct Counts: Decodable {
        struct CacheCreation: Decodable {
            var ephemeral_5m_input_tokens: Int?
            var ephemeral_1h_input_tokens: Int?
        }

        var type: String?
        var model: String?
        var input_tokens: Int?
        var output_tokens: Int?
        var cache_read_input_tokens: Int?
        var cache_creation_input_tokens: Int?
        var cache_creation: CacheCreation?

        var tokens: TokenUsage {
            let hour = cache_creation?.ephemeral_1h_input_tokens ?? 0
            let fiveMinutes = max(cache_creation?.ephemeral_5m_input_tokens ?? 0, (cache_creation_input_tokens ?? 0) - hour)
            return TokenUsage(
                input: input_tokens ?? 0, output: output_tokens ?? 0, cacheRead: cache_read_input_tokens ?? 0,
                cacheWrite5m: fiveMinutes, cacheWrite1h: hour
            )
        }
    }

    struct Conditions: Decodable {
        struct ServerTools: Decodable { var web_search_requests: Int? }

        var iterations: [Counts]?
        var speed: String?
        var service_tier: String?
        var inference_geo: String?
        var server_tool_use: ServerTools?
    }

    struct Usage: Decodable {
        var total: Counts
        var conditions: Conditions

        init(from decoder: any Decoder) throws {
            total = try Counts(from: decoder)
            conditions = try Conditions(from: decoder)
        }

        var parts: [Counts] { conditions.iterations.flatMap { $0.isEmpty ? nil : $0 } ?? [total] }

        func dollars(model: String?) -> Double? {
            let kinds = Set(parts.compactMap(\.type))
            let fast = conditions.speed == "fast"
            guard kinds.isSubset(of: ["message", "compaction", "advisor_message"]) || (parts.count == 1 && kinds == ["fallback_message"]),
                  fast || [nil, "standard"].contains(conditions.speed),
                  !(fast && kinds.contains("advisor_message")),
                  [nil, "standard"].contains(conditions.service_tier),
                  [nil, "", "not_available", "global", "us"].contains(conditions.inference_geo)
            else { return nil }
            var sum = Double(conditions.server_tool_use?.web_search_requests ?? 0) * ModelPrices.dollarsPerWebSearch
            for part in parts {
                guard let name = part.model ?? (part.type == "advisor_message" ? nil : model),
                      let dollars = ModelPrices.dollars(
                          for: part.tokens, model: name, fast: fast, inUnitedStates: conditions.inference_geo == "us"
                      )
                else { return nil }
                sum += dollars
            }
            return sum
        }
    }

    var type: String?
    var requestId: String?
    var message: Message?
}

struct UsageResponse {
    struct Key: Hashable {
        var message: String
        var request: String?
    }

    var output: Int
    var usage: SessionUsage

    static func read(_ line: Data) -> (key: Key, response: UsageResponse)? {
        guard let record = try? JSONDecoder().decode(UsageRecord.self, from: line), record.type == "assistant",
              let message = record.message, let id = message.id, let usage = message.usage, message.model?.hasPrefix("<") != true
        else { return nil }
        let tokens = usage.parts.reduce(TokenUsage()) { $0 + $1.tokens }
        let response = UsageResponse(
            output: usage.total.tokens.output, usage: SessionUsage(tokens: tokens, estimatedDollars: usage.dollars(model: message.model))
        )
        return (Key(message: id, request: record.requestId), response)
    }

    static func larger(_ left: UsageResponse, _ right: UsageResponse) -> UsageResponse { right.output >= left.output ? right : left }
}
