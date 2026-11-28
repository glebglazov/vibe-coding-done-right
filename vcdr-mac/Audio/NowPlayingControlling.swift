/// The system's Now Playing controls, as media pause during recording uses
/// them. `MediaRemoteClient` is the real one.
protocol NowPlayingControlling: Sendable {
    /// Whether these controls work on this Mac.
    func test() async -> Bool
    func getNowPlaying() async -> MediaRemoteClient.NowPlayingInfo?
    func pause() async
    func play() async
}

extension MediaRemoteClient: NowPlayingControlling {}
