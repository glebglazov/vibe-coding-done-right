import Foundation
@testable import vcdr_mac

/// Test double for `AIProcessingPort`. Pops one result per `process(...)` call
/// from a scripted list, recording the arguments of each call so tests can
/// assert exact parity between the initial attempt and any retry.
///
/// If a test configures `.failure(...)` then `.success(...)`, asserting that
/// the `structuredText` received on both calls is identical mechanically
/// proves that the initial attempt and the retry share one code path.
///
/// Main-actor isolated, as the app module's default isolation makes
/// `AIProcessingPort`; that isolation is also what makes it `Sendable`.
@MainActor
final class ScriptedAIProcessing: AIProcessingPort {

    struct ReceivedCall: Equatable, Sendable {
        let structuredText: String
        let modeID: UUID
        let spellingHints: SpellingHints
        let apiKey: String
        let parameterValues: [String: String]
    }

    private var pending: [Result<String, Error>]
    private(set) var receivedCalls: [ReceivedCall] = []

    /// While true, each call waits until `releaseCalls()`, the seam a test
    /// uses to act while the run is executing.
    var holdsCallsOpen = false
    private var heldCalls: [CheckedContinuation<Void, Never>] = []
    var heldCallCount: Int { heldCalls.count }

    /// Lets every held call finish, and stops holding the ones after.
    func releaseCalls() {
        holdsCallsOpen = false
        heldCalls.forEach { $0.resume() }
        heldCalls = []
    }

    nonisolated init(results: [Result<String, Error>]) {
        self.pending = results
    }

    func process(
        structuredText: String,
        mode: Mode,
        spellingHints: SpellingHints,
        apiKey: String,
        parameterValues: [String: String]
    ) async throws -> String {
        receivedCalls.append(
            ReceivedCall(
                structuredText: structuredText,
                modeID: mode.id,
                spellingHints: spellingHints,
                apiKey: apiKey,
                parameterValues: parameterValues
            )
        )
        if holdsCallsOpen {
            await withCheckedContinuation { heldCalls.append($0) }
        }
        guard !pending.isEmpty else {
            throw TestError.outOfScriptedResults
        }
        let next = pending.removeFirst()
        switch next {
        case .success(let text): return text
        case .failure(let error): throw error
        }
    }

    enum TestError: Error, LocalizedError {
        case outOfScriptedResults

        var errorDescription: String? {
            "ScriptedAIProcessing: no more scripted results"
        }
    }
}
