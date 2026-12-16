import Foundation
import os
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// Scriptable fake `LLMAdapter` for driving the `ProviderCascade` suite without
/// touching the network. The attempt counter is lock-guarded so it stays correct
/// across the timeout race task group inside `ProviderCascade`. Uses
/// `OSAllocatedUnfairLock` because its `withLock` is async-context-safe, unlike
/// `NSLock.lock()`. Consolidates the platform `FakeLLMProvider` test doubles.
final class FakeLLMAdapter: LLMAdapter {
    enum Behavior: Sendable {
        /// Return `output` on every call.
        case alwaysSucceed(output: String)
        /// Throw on the first `failures` calls, then return `output`.
        case succeedAfter(failures: Int, output: String)
        /// Throw on every call.
        case alwaysThrow
        /// Simulate a cancelled primary call.
        case cancel
        /// Sleep far past any realistic timeout (never returns within a budget).
        case hang
        /// Stream `parts`, one each `interval`, then finish complete.
        case streamParts([String], interval: Duration)
        /// Stream `parts` at once, then send nothing more.
        case stallAfter(parts: [String])
        /// Throw a cut response on every call.
        case outputLimit
    }

    struct FakeError: Error {}

    let displayName: String
    private let behavior: Behavior
    private let attemptCount = OSAllocatedUnfairLock(initialState: 0)

    init(displayName: String = "Fake", behavior: Behavior) {
        self.displayName = displayName
        self.behavior = behavior
    }

    /// Number of times `process` has been entered.
    var attempts: Int {
        attemptCount.withLock { $0 }
    }

    func process(text: String, systemPrompt: String) async throws -> String {
        try await stream(text: text, systemPrompt: systemPrompt).joined()
    }

    func stream(text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error> {
        let attempt = attemptCount.withLock { count -> Int in
            count += 1
            return count
        }
        switch behavior {
        case .streamParts(let parts, let interval):
            return AsyncThrowingStream { continuation in
                let task = Task {
                    for part in parts {
                        try await Task.sleep(for: interval)
                        continuation.yield(part)
                    }
                    continuation.finish()
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        case .stallAfter(let parts):
            return AsyncThrowingStream { continuation in
                for part in parts { continuation.yield(part) }
                let task = Task { try await Task.sleep(for: .seconds(3600)) }
                continuation.onTermination = { _ in task.cancel() }
            }
        default:
            return singlePartStream { [self] in try await whole(attempt: attempt) }
        }
    }

    private func whole(attempt: Int) async throws -> String {

        switch behavior {
        case .alwaysSucceed(let output):
            return output
        case .succeedAfter(let failures, let output):
            if attempt <= failures { throw FakeError() }
            return output
        case .alwaysThrow:
            throw FakeError()
        case .cancel:
            throw CancellationError()
        case .hang:
            try await Task.sleep(for: .seconds(3600))
            return ""
        case .outputLimit:
            throw CloudAIClientError.outputLimitReached(provider: .gemini)
        case .streamParts, .stallAfter:
            preconditionFailure("streamed in stream(text:systemPrompt:)")
        }
    }
}
