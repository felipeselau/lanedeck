import Foundation
import WorkCore

public struct WorktreeCloser: Sendable {
    private let reader: GitReader

    public init(reader: GitReader) { self.reader = reader }

    public enum Outcome: Equatable, Sendable {
        case closed
        case refused(CloseReview)
        case failed(String)
    }

    public func close(_ item: WorkItem, confirmed review: CloseReview) async -> Outcome {
        let fresh = await reader.inspect(item)
        guard fresh.isAllowed, Self.withoutSizes(fresh) == Self.withoutSizes(review) else {
            return .refused(await reader.measured(fresh))
        }
        do {
            let result = try await reader.runner.run(
                ["worktree", "remove", fresh.path], in: item.repository.commonDirectory, timeout: 900
            )
            if result.succeeded { return .closed }
            let message = result.errorText.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(message.isEmpty ? "git worktree remove: \(result.status)" : message)
        } catch {
            return .failed(String(describing: error))
        }
    }

    private static func withoutSizes(_ review: CloseReview) -> CloseReview {
        var review = review
        for index in review.ignored.indices { review.ignored[index].bytes = nil }
        return review
    }
}
