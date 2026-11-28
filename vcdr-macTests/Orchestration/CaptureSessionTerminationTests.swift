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

    @Test("A quit while idle returns at once and saves nothing")
    @MainActor
    func quitWhileIdleSavesNothing() async {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }

        await env.session.endForTermination()

        #expect(env.session.status.phase == .idle)
        #expect(env.history.conversations.isEmpty)
    }
}
