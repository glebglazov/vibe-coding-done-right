import SwiftUI

/// The microphone mark of a History entry that has a stored recording, with
/// the recording's length, and a pin while Pin is on offer.
struct RecordingMark: View {
    let recording: StoredRecording
    let isPlaying: Bool
    let showsPin: Bool

    var body: some View {
        HStack(spacing: 2) {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "mic.fill")
            Text(recording.duration.formatted(.time(pattern: .minuteSecond)))
                .monospacedDigit()
            if showsPin, recording.isPinned {
                Image(systemName: "pin.fill")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help(isPlaying ? "Playing the recording" : "This entry has a stored recording")
    }
}

/// The recording's actions in a History entry's context menu.
struct RecordingMenuItems: View {
    let recording: StoredRecording
    let actions: HistoryRecordingActions

    var body: some View {
        Button(actions.isPlaying(recording) ? "Stop Playing" : "Play Recording") {
            actions.togglePlayback(recording)
        }
        Button("Show Recording in Finder") {
            actions.showInFinder(recording)
        }
        if actions.showsPin {
            Button(recording.isPinned ? "Unpin Recording" : "Pin Recording") {
                actions.togglePin(recording)
            }
        }
    }
}

/// A History row's last line: when the entry was captured, and its
/// recording's mark when it has one.
struct CaptureTimeLine: View {
    let conversation: Conversation
    let recordingActions: HistoryRecordingActions

    var body: some View {
        HStack(spacing: 6) {
            Text(conversation.capturedAt.formatted(
                .dateTime.month(.abbreviated).day().hour().minute()
            ))
            .font(.caption)
            .foregroundStyle(.secondary)
            if let recording = recordingActions.recording(for: conversation.id) {
                RecordingMark(
                    recording: recording,
                    isPlaying: recordingActions.isPlaying(recording),
                    showsPin: recordingActions.showsPin
                )
            }
        }
    }
}
