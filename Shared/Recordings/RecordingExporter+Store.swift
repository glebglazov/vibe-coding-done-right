import Foundation

extension RecordingExporter {
    /// The archive of every recording in `store` whose History entry
    /// `history` still holds. The zip is made on a GCD thread.
    @MainActor
    static func makeArchive(of store: any RecordingStore, history: any ConversationReading) async throws -> URL {
        let recordings = store.recordings
        let conversations = await history.conversations(withIDs: Set(recordings.keys))
        let rows = RecordingExportRow.rows(for: recordings.values, conversations: conversations)
        return try await withThrowingBlockingTask(qos: .userInitiated) {
            try makeArchive(rows: rows, recordings: recordings)
        }
    }
}
