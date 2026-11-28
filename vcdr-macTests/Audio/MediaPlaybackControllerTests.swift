import Foundation
import Testing
@testable import vcdr_mac

/// Media paused for a recording plays again when the last recording that
/// paused it ends, and a resume never undoes a newer recording's pause.
@Suite("Media pause during recording")
@MainActor
struct MediaPlaybackControllerTests {

    private static let settleDuration: Duration = .milliseconds(200)

    @Test("Two pauses and one resume keep playback paused; the second resume plays it again")
    func olderResumeKeepsTheNewerPause() async {
        let player = FakeNowPlaying()
        let media = MediaPlaybackController(nowPlaying: player)

        media.pauseIfNeeded()
        #expect(await waitFor { !player.isPlaying })
        media.pauseIfNeeded()
        await media.resumeIfNeeded()
        try? await Task.sleep(for: Self.settleDuration)
        #expect(!player.isPlaying)

        await media.resumeIfNeeded()
        #expect(player.isPlaying)
    }

    @Test("A resume that waits on a slow pause leaves the next pause in place")
    func resumeOfASlowPauseLeavesTheNextPause() async {
        let player = FakeNowPlaying(holdsPauses: true)
        let media = MediaPlaybackController(nowPlaying: player)

        media.pauseIfNeeded()
        #expect(await waitFor { player.heldPauseCount == 1 })
        let olderResume = Task { await media.resumeIfNeeded() }
        try? await Task.sleep(for: Self.settleDuration)
        media.pauseIfNeeded()
        player.releasePauses()
        await olderResume.value
        try? await Task.sleep(for: Self.settleDuration)
        player.releasePauses()
        try? await Task.sleep(for: Self.settleDuration)
        #expect(!player.isPlaying)

        await media.resumeIfNeeded()
        #expect(player.isPlaying)
    }

    @Test("An AppleScript that hangs is ended after its time limit")
    func hungAppleScriptIsEnded() async {
        let timeLimit: Duration = .milliseconds(500)
        let runner = AppleScriptRunner(timeLimit: timeLimit)
        var output: String?? = .none

        let run = Task { output = .some(await runner.run("delay 30")) }
        defer { run.cancel() }

        #expect(await waitFor(timeout: timeLimit + .seconds(3)) { output != nil })
        #expect(output == .some(nil))
    }
}
