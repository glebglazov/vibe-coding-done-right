import AVFoundation
import Foundation
import Observation
import OSLog

/// Plays one stored recording at a time, so a History entry's audio can be
/// checked against the text the model made of it. Starting another recording
/// stops the one playing.
@MainActor
@Observable
final class RecordingPlayer: NSObject, AVAudioPlayerDelegate {
    /// The History entry whose recording is playing.
    private(set) var playingID: UUID?

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private let session: any PlaybackSession

    init(session: (any PlaybackSession)? = nil) {
        self.session = session ?? NoPlaybackSession()
        super.init()
    }

    /// Plays the recording, or stops it when it is the one playing.
    func toggle(_ recording: StoredRecording) {
        let wasPlaying = playingID == recording.id
        stop()
        guard !wasPlaying else { return }
        session.begin()
        do {
            let player = try AVAudioPlayer(contentsOf: recording.url)
            player.delegate = self
            guard player.play() else {
                Logger.recordings.error("Recording \(recording.id) did not start playing")
                session.end()
                return
            }
            self.player = player
            playingID = recording.id
        } catch {
            Logger.recordings.error("Recording \(recording.id) not playable: \(error)")
            session.end()
        }
    }

    func stop() {
        let wasPlaying = player != nil
        player?.stop()
        player = nil
        playingID = nil
        if wasPlaying { session.end() }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let finished = ObjectIdentifier(player)
        Task { @MainActor in
            guard let current = self.player, ObjectIdentifier(current) == finished else { return }
            self.stop()
        }
    }
}
