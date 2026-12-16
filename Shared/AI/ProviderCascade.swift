import Foundation
import os

/// The shared `Provider Cascade`: retry the primary up to `maxAttempts` (1 for
/// on-device, more for cloud), and on exhaustion fall through to `fallback`
/// once. Two limits bound the wait, so a long response that keeps coming is
/// never cut short while a stalled backend still fails fast:
/// - `firstTextTimeout`, from the start of the call to the first text part,
///   over all attempts. No attempt starts after it;
/// - `gapTimeout`, the longest wait for the next part once text arrives.
///
/// Throws `AITimedOut` when a limit is spent with no terminal error, or
/// rethrows the primary's last error otherwise — so the caller can substitute
/// local text and map the outcome onto its status. `fallback` may be nil
/// (no on-device fallback configured); a nil fallback simply rethrows the last
/// error, with no special-casing.
///
/// The cascade receives its primary, fallback, attempt limit, and time limits
/// from platform AI Provider Selection — it never reads Mode, AI Prompt Mode,
/// or any settings itself.
struct ProviderCascade: LLMAdapter {
    let primary: any LLMAdapter
    let fallback: (any LLMAdapter)?
    let maxAttempts: Int
    let firstTextTimeout: Duration
    let gapTimeout: Duration

    var displayName: String { primary.displayName }

    /// Thrown when a time limit is spent without a terminal error and no
    /// fallback produced a result.
    struct AITimedOut: Error {}

    func process(text: String, systemPrompt: String) async throws -> String {
        let firstTextDeadline = ContinuousClock.now + firstTextTimeout
        let attempts = max(1, maxAttempts)
        var lastError: Error?

        for attempt in 1...attempts {
            guard ContinuousClock.now < firstTextDeadline else {
                return try await fallbackOr(throwing: AITimedOut(), text: text, systemPrompt: systemPrompt)
            }

            do {
                if let result = try await watch(text: text, systemPrompt: systemPrompt, firstTextDeadline: firstTextDeadline) {
                    return result
                }
                // The watchdog won: no text came in time.
                return try await fallbackOr(throwing: AITimedOut(), text: text, systemPrompt: systemPrompt)
            } catch is CancellationError {
                // A cancelled call gives up to the fallback / local text rather
                // than propagating.
                return try await fallbackOr(throwing: AITimedOut(), text: text, systemPrompt: systemPrompt)
            } catch {
                lastError = error
                if attempt == attempts || !Self.isWorthRetrying(error) {
                    return try await fallbackOr(throwing: error, text: text, systemPrompt: systemPrompt)
                }
                // Otherwise loop: a fast error retries within the first-text limit.
            }
        }

        return try await fallbackOr(throwing: lastError ?? AITimedOut(), text: text, systemPrompt: systemPrompt)
    }

    /// The same request reaches the same output limit again, and only after
    /// the whole long response is written once more.
    private static func isWorthRetrying(_ error: Error) -> Bool {
        if case .outputLimitReached = error as? CloudAIClientError { return false }
        return true
    }

    /// Reads the primary's stream against a watchdog. Returns the whole text,
    /// or `nil` when the watchdog finds no part within its limit: before the
    /// first part that is `firstTextDeadline`, after it `gapTimeout` from the
    /// last part.
    private func watch(text: String, systemPrompt: String, firstTextDeadline: ContinuousClock.Instant) async throws -> String? {
        let lastPartAt = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)

        return try await withThrowingTaskGroup(of: String?.self) { group in
            group.addTask { [primary] in
                var output = ""
                for try await part in primary.stream(text: text, systemPrompt: systemPrompt) {
                    lastPartAt.withLock { $0 = .now }
                    output += part
                }
                // A cancelled stream ends without an error; its text is partial.
                try Task.checkCancellation()
                return output
            }
            group.addTask { [gapTimeout] in
                while true {
                    let due = lastPartAt.withLock { $0 }.map { $0 + gapTimeout } ?? firstTextDeadline
                    if ContinuousClock.now >= due { return nil }
                    try await Task.sleep(until: due, clock: .continuous)
                }
            }
            for try await result in group {
                group.cancelAll()
                return result
            }
            return nil
        }
    }

    /// Tries the fallback once (all its errors swallowed → fall through). If it
    /// has no result, rethrows `error` for the caller to classify.
    private func fallbackOr(throwing error: Error, text: String, systemPrompt: String) async throws -> String {
        if let fallback, let result = try? await fallback.process(text: text, systemPrompt: systemPrompt) {
            return result
        }
        throw error
    }
}
