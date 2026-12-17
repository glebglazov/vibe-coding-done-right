import SwiftUI

/// The microphone mark of a History entry that has a stored recording, with
/// the recording's length, and a pin while Pin is on offer.
struct RecordingMark: View {
    private static let fontSize: CGFloat = 11
    private static let spacing: CGFloat = 3

    let recording: StoredRecording
    let isPlaying: Bool
    let showsPin: Bool
    let theme: Theme

    var body: some View {
        HStack(spacing: Self.spacing) {
            Image(systemName: isPlaying ? "speaker.wave.2.fill" : "mic.fill")
            Text(recording.duration.formatted(.time(pattern: .minuteSecond)))
                .monospacedDigit()
            if showsPin, recording.isPinned {
                Image(systemName: "pin.fill")
            }
        }
        .font(.system(size: Self.fontSize, weight: .medium))
        .foregroundStyle(theme.onSurfaceVariant)
        .accessibilityLabel(isPlaying ? "Playing the recording" : "Has a stored recording")
    }
}

/// The recording's actions in a History row's long-press menu.
struct RecordingMenuItems: View {
    let recording: StoredRecording
    let actions: HistoryRecordingActions

    var body: some View {
        Button(actions.isPlaying(recording) ? "Stop Playing" : "Play Recording",
               systemImage: actions.isPlaying(recording) ? "stop.fill" : "play.fill") {
            actions.togglePlayback(recording)
        }
        Button("Share Recording…", systemImage: "square.and.arrow.up") {
            actions.share(recording)
        }
        if actions.showsPin {
            Button(recording.isPinned ? "Unpin Recording" : "Pin Recording",
                   systemImage: recording.isPinned ? "pin.slash" : "pin") {
                actions.togglePin(recording)
            }
        }
    }
}
