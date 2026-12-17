import AppKit
import Foundation

/// What a History row can do with its entry's stored recording. Pin shows
/// only while the Diagnostics surfaces are shown; a pin made then stays, and
/// keeps the recording exempt, after they are hidden.
@MainActor
struct HistoryRecordingActions {
    let store: any RecordingStore
    let player: RecordingPlayer
    let showsPin: Bool

    func recording(for conversationID: UUID) -> StoredRecording? {
        store.recordings[conversationID]
    }

    func isPlaying(_ recording: StoredRecording) -> Bool {
        player.playingID == recording.id
    }

    func togglePlayback(_ recording: StoredRecording) {
        player.toggle(recording)
    }

    func showInFinder(_ recording: StoredRecording) {
        NSWorkspace.shared.activateFileViewerSelecting([recording.url])
    }

    func togglePin(_ recording: StoredRecording) {
        Task { await store.setPinned(!recording.isPinned, for: recording.id) }
    }
}
