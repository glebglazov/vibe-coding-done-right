import Foundation

/// What a platform must do around a recording's playback so the sound comes
/// out and nothing else breaks. macOS needs nothing; iOS shares one audio
/// session with the Hot Mic Session, so it prepares and hands it back.
@MainActor
protocol PlaybackSession: AnyObject {
    /// Called before the first sample plays.
    func begin()
    /// Called when playback stopped or finished.
    func end()
}

/// The playback session of a platform with one audio route per app.
@MainActor
final class NoPlaybackSession: PlaybackSession {
    func begin() {}
    func end() {}
}
