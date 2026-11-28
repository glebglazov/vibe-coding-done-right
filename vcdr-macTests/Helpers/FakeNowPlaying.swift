@testable import vcdr_mac

/// Now Playing controls with one player that is playing at the start. A held
/// pause waits inside the pause command until the test releases it.
@MainActor
final class FakeNowPlaying: NowPlayingControlling {
    private(set) var isPlaying = true
    private let holdsPauses: Bool
    private var heldPauses: [CheckedContinuation<Void, Never>] = []

    var heldPauseCount: Int { heldPauses.count }

    init(holdsPauses: Bool = false) {
        self.holdsPauses = holdsPauses
    }

    func test() async -> Bool { true }

    func getNowPlaying() async -> MediaRemoteClient.NowPlayingInfo? {
        MediaRemoteClient.NowPlayingInfo(isPlaying: isPlaying, title: nil, bundleIdentifier: nil)
    }

    func pause() async {
        if holdsPauses {
            await withCheckedContinuation { heldPauses.append($0) }
        }
        isPlaying = false
    }

    func play() async {
        isPlaying = true
    }

    func releasePauses() {
        let released = heldPauses
        heldPauses = []
        released.forEach { $0.resume() }
    }
}
