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

        let older = media.pauseIfNeeded()
        #expect(await waitFor { !player.isPlaying })
        let newer = media.pauseIfNeeded()
        await media.resume(older)
        try? await Task.sleep(for: Self.settleDuration)
        #expect(!player.isPlaying)

        await media.resume(newer)
        #expect(player.isPlaying)
    }

    @Test("A pause resumed twice does not end the pause a newer recording holds")
    func secondResumeOfOnePauseKeepsTheNewerPause() async {
        let player = FakeNowPlaying()
        let media = MediaPlaybackController(nowPlaying: player)

        let older = media.pauseIfNeeded()
        #expect(await waitFor { !player.isPlaying })
        await media.resume(older)
        let newer = media.pauseIfNeeded()
        #expect(await waitFor { !player.isPlaying })
        await media.resume(older)
        try? await Task.sleep(for: Self.settleDuration)
        #expect(!player.isPlaying)

        await media.resume(newer)
        #expect(player.isPlaying)
    }

    @Test("A resume that waits on a slow pause leaves the next pause in place")
    func resumeOfASlowPauseLeavesTheNextPause() async {
        let player = FakeNowPlaying(holdsPauses: true)
        let media = MediaPlaybackController(nowPlaying: player)

        let older = media.pauseIfNeeded()
        #expect(await waitFor { player.heldPauseCount == 1 })
        let olderResume = Task { await media.resume(older) }
        try? await Task.sleep(for: Self.settleDuration)
        let newer = media.pauseIfNeeded()
        player.releasePauses()
        await olderResume.value
        try? await Task.sleep(for: Self.settleDuration)
        player.releasePauses()
        try? await Task.sleep(for: Self.settleDuration)
        #expect(!player.isPlaying)

        await media.resume(newer)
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
