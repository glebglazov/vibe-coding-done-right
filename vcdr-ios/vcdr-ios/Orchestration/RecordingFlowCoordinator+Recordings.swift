import Foundation

extension RecordingFlowCoordinator {
    /// At launch, deletes the stored recordings whose History entry is gone:
    /// deleted on another device, or never written because the run failed
    /// after its transcript. Reads every entry id, so it waits until the
    /// store has read its folder and does nothing when that folder is empty.
    func sweepOrphanRecordings(in history: LocalHistoryStore) {
        Task { [recordingStore] in
            await recordingStore.load()
            guard !recordingStore.recordings.isEmpty else { return }
            let entryIDs = await history.conversationIDs(matching: { _ in true })
            await recordingStore.deleteOrphans(keepingEntries: Set(entryIDs))
        }
    }
}
