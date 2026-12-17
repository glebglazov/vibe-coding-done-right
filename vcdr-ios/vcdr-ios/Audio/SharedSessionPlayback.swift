import AVFoundation
import Foundation
import OSLog

/// Plays a stored recording on the one audio session the Hot Mic Session also
/// uses. It never changes a live `.playAndRecord` session, because that would
/// break the recording that may start at any moment. Otherwise it asks for
/// `.playback` with `.mixWithOthers`: the sound plays with the silent switch
/// on and music keeps playing. The recorder applies its own category again
/// every time it activates the session, so nothing here outlives a recording.
@MainActor
final class SharedSessionPlayback: PlaybackSession {
    func begin() {
        let session = AVAudioSession.sharedInstance()
        if session.category == .playAndRecord {
            // The earpiece is the default output of this category, too quiet
            // for a recording. The recorder bumps it the same way.
            if !AudioRecorder.hasExternalOutput(session) {
                try? session.overrideOutputAudioPort(.speaker)
            }
            return
        }
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        } catch {
            Logger.recordings.error("Playback session not set: \(error)")
        }
    }

    func end() {}
}
