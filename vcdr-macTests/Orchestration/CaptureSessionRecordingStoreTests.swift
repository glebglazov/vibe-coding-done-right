import Foundation
import Testing
@testable import vcdr_mac

/// A recording that becomes a History entry goes to the Recording Store
/// when "Keep recent recordings" is on, under that entry's id.
@Suite("CaptureSession — Recording Store")
struct CaptureSessionRecordingStoreTests {

    private static let testRecordingDuration: Duration = .milliseconds(100)
    private static let pollInterval: Duration = .milliseconds(20)
    private static let pollTimeout: Duration = .seconds(2)
    /// How long a recording that is not kept gets to show up anyway.
    private static let notKeptSettleDuration: Duration = .milliseconds(300)

    @MainActor
    private func dictate(_ env: CaptureSessionTestEnvironment) async {
        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        try? await Task.sleep(for: Self.testRecordingDuration)
        env.session.toggle()
        #expect(await env.waitForRest())
        _ = await env.session.waitForNextIdle(timeout: Self.pollTimeout)
    }

    @MainActor
    private func poll(_ condition: () -> Bool) async -> Bool {
        let start = ContinuousClock.now
        while start.duration(to: .now) < Self.pollTimeout {
            if condition() { return true }
            try? await Task.sleep(for: Self.pollInterval)
        }
        return condition()
    }

    @Test("With the switch on, a transcribed recording is kept under its History entry's id")
    @MainActor
    func keepsTheRecordingOfAHistoryEntry() async {
        let env = CaptureSessionTestEnvironment(mockProvider: MockTranscriptionProvider(result: "Hello world"))
        defer { env.cleanup() }
        env.recordingStore.isEnabled = true

        await dictate(env)

        let entry = env.history.conversations.first
        #expect(entry != nil)
        #expect(await poll { env.recordingStore.recordings.count == 1 })
        #expect(env.recordingStore.recordings.keys.first == entry?.id)
    }

    @Test("With the switch off, nothing is kept")
    @MainActor
    func switchOffKeepsNothing() async {
        let env = CaptureSessionTestEnvironment(mockProvider: MockTranscriptionProvider(result: "Hello world"))
        defer { env.cleanup() }

        await dictate(env)
        try? await Task.sleep(for: Self.notKeptSettleDuration)

        #expect(env.history.conversations.count == 1)
        #expect(env.recordingStore.recordings.isEmpty)
    }

    @Test("A recording with no speech has no History entry, so it is not kept")
    @MainActor
    func noSpeechIsNotKept() async {
        let env = CaptureSessionTestEnvironment(mockProvider: MockTranscriptionProvider(result: ""))
        defer { env.cleanup() }
        env.recordingStore.isEnabled = true

        await dictate(env)
        try? await Task.sleep(for: Self.notKeptSettleDuration)

        #expect(env.recordingStore.recordings.isEmpty)
    }

    @Test("A discarded recording is kept under its Discarded Conversation's id")
    @MainActor
    func keepsADiscardedRecording() async {
        let env = CaptureSessionTestEnvironment(mockProvider: MockTranscriptionProvider(result: "discarded words"))
        defer { env.cleanup() }
        env.recordingStore.isEnabled = true

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        try? await Task.sleep(for: Self.testRecordingDuration)
        env.session.cancel()
        await env.discardedCaptures.awaitFinalizations()

        let entry = env.history.conversations.first
        #expect(entry?.status.isDiscarded == true)
        #expect(env.recordingStore.recordings.keys.first == entry?.id)
    }
}
