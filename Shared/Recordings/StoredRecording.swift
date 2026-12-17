import Foundation

/// One recording in the Recording Store: the audio of one History entry,
/// named by the entry's `Conversation.id`.
nonisolated struct StoredRecording: Equatable, Sendable, Identifiable {
    /// The `Conversation.id` of the History entry this is the audio of.
    let id: UUID
    let url: URL
    let byteCount: Int64
    let duration: Duration
    /// When the recording was made: its file's creation date, which a move into
    /// the store keeps. Rolling deletion removes the oldest first.
    let storedAt: Date
    /// A Pinned Recording: rolling deletion never removes it.
    var isPinned: Bool
}

/// What the Recordings section shows under "Stored".
nonisolated struct RecordingStoreSummary: Equatable, Sendable {
    let count: Int
    let byteCount: Int64
    let pinnedCount: Int
    /// The pinned recordings alone fill the size cap, so every new recording
    /// is deleted as soon as it is stored.
    let isFullOfPinned: Bool

    init(recordings: some Collection<StoredRecording>, cap: RecordingStoreCap) {
        count = recordings.count
        byteCount = recordings.reduce(0) { $0 + $1.byteCount }
        let pinned = recordings.filter(\.isPinned)
        pinnedCount = pinned.count
        isFullOfPinned = !pinned.isEmpty && pinned.reduce(0) { $0 + $1.byteCount } >= cap.byteLimit
    }
}

extension RecordingStoreSummary {
    /// "37 recordings · 71 MB · 2 pinned".
    var label: String {
        var parts = [
            count == 1 ? "1 recording" : "\(count) recordings",
            ByteCountFormatter.string(fromByteCount: byteCount, countStyle: .file)
        ]
        if pinnedCount > 0 {
            parts.append("\(pinnedCount) pinned")
        }
        return parts.joined(separator: " · ")
    }
}
