import Foundation
import Testing
@testable import vcdr_mac

/// VCDR asked to quit while it records, as a newer VCDR process asks the older
/// one: the recording ends as a Discard, and its words reach History before
/// the process may go.
@Suite("CaptureSession — Termination")
struct CaptureSessionTerminationTests {

    private static let testRecordingDuration: Duration = .milliseconds(100)

    @Test("A quit while recording saves the words to History before it returns")
    @MainActor
    func quitWhileRecordingSavesTheWords() async {
        let env = CaptureSessionTestEnvironment(
            mockProvider: MockTranscriptionProvider(result: "words before the quit")
        )
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        try? await Task.sleep(for: Self.testRecordingDuration)
        await env.session.endForTermination()

        #expect(env.session.status.phase == .idle)
        #expect(env.history.conversations.map(\.inputText) == ["words before the quit"])
    }

    @Test("A quit while transcribing returns once the words are in History")
    @MainActor
    func quitWhileTranscribingSavesTheWords() async throws {
        let env = CaptureSessionTestEnvironment(
            mockProvider: MockTranscriptionProvider(result: "words being transcribed", holdsTranscriptionsOpen: true)
        )
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.session.toggle()
        #expect(await waitFor { env.mockProvider.transcribeCallCount == 1 })

        let savedWhenQuitReturned = quitAndReadHistory(env)
        try await Task.sleep(for: Self.testRecordingDuration)
        env.mockProvider.releaseTranscriptions()

        #expect(await savedWhenQuitReturned.value == ["words being transcribed"])
    }

    @Test("A quit while executing returns once the run has finished and its words are in History")
    @MainActor
    func quitWhileExecutingSavesTheWords() async throws {
        let env = CaptureSessionTestEnvironment(
            mockProvider: MockTranscriptionProvider(result: "words being processed"),
            aiResults: [.success("Processed words.")],
            modeProcessing: .cloudAI
        )
        defer { env.cleanup() }
        env.scriptedAI.holdsCallsOpen = true

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.session.toggle()
        #expect(await waitFor { env.scriptedAI.heldCallCount == 1 })
        #expect(env.session.status.phase == .executing)

        let savedWhenQuitReturned = quitAndReadHistory(env)
        try await Task.sleep(for: Self.testRecordingDuration)
        env.scriptedAI.releaseCalls()

        #expect(await savedWhenQuitReturned.value == ["words being processed"])
    }

    @Test("A quit while a preview waits for confirmation saves the preview to History")
    @MainActor
    func quitWhilePreviewingSavesThePreview() async {
        let env = CaptureSessionTestEnvironment(
            mockProvider: MockTranscriptionProvider(result: "words in the preview"),
            modePreview: true
        )
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .awaitingPreview })

        await env.session.endForTermination()

        #expect(env.history.conversations.map(\.inputText) == ["words in the preview"])
    }

    @Test("A quit while idle returns at once and saves nothing")
    @MainActor
    func quitWhileIdleSavesNothing() async {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }

        await env.session.endForTermination()

        #expect(env.session.status.phase == .idle)
        #expect(env.history.conversations.isEmpty)
    }

    /// Quits, and reads History the moment the quit lets the process go.
    @MainActor
    private func quitAndReadHistory(_ env: CaptureSessionTestEnvironment) -> Task<[String], Never> {
        Task {
            await env.session.endForTermination()
            return env.history.conversations.map(\.inputText)
        }
    }
}
