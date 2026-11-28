import Foundation
import Testing
@testable import vcdr_mac

/// Media paused for a Capture Session run plays again once, when that run is
/// done with it, and never while a newer run records.
@Suite("CaptureSession — Media Pause")
@MainActor
struct CaptureSessionMediaPauseTests {

    /// Long enough for the stop path's settle delay to pass, and its resume
    /// to run.
    private static let settleDelayAndResume: Duration =
        CaptureSession.audioSettleDelayBeforeResume + .milliseconds(300)

    @Test("A run cancelled while it transcribes does not play media during the next recording")
    func cancelledRunDoesNotPlayMediaDuringTheNextRecording() async throws {
        let player = FakeNowPlaying()
        let env = CaptureSessionTestEnvironment(
            mockProvider: MockTranscriptionProvider(holdsTranscriptionsOpen: true),
            nowPlaying: player
        )
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        #expect(await waitFor { !player.isPlaying })
        env.session.toggle()
        #expect(await waitFor { env.mockProvider.transcribeCallCount == 1 })
        env.session.cancel()

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        try await Task.sleep(for: Self.settleDelayAndResume)
        #expect(player.isPlaying == false, "Media plays while the second run records")

        env.session.toggle()
        #expect(await waitFor(timeout: Self.settleDelayAndResume + .seconds(1)) { player.isPlaying })
        env.mockProvider.releaseTranscriptions(throwing: CancellationError())
    }
}
