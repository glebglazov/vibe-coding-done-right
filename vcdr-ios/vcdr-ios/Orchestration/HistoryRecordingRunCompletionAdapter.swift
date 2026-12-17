import Foundation

@MainActor
final class HistoryRecordingRunCompletionAdapter: RecordingRunCompletionAdapter {
    private var history: (any HistoryStore)?
    /// Where a run's audio goes once its History entry is written. Nil:
    /// nothing keeps audio, and the file is deleted.
    private let recordingStore: (any RecordingStore)?
    private var pendingSuccesses: [RecordingRunSuccess] = []

    init(history: (any HistoryStore)? = nil, recordingStore: (any RecordingStore)? = nil) {
        self.history = history
        self.recordingStore = recordingStore
    }

    func complete(_ terminalState: RecordingRunTerminalState) async {
        guard case .success(let success) = terminalState else { return }

        guard let history else {
            pendingSuccesses.append(success)
            return
        }
        record(success, in: history)
    }

    func setHistory(_ history: any HistoryStore) {
        guard self.history == nil else { return }
        self.history = history
        for success in pendingSuccesses {
            record(success, in: history)
        }
        pendingSuccesses.removeAll()
    }

    private func record(_ success: RecordingRunSuccess, in history: any HistoryStore) {
        history.record(
            conversationID: success.conversationID,
            inputSegments: [InputSegment(text: success.transcript)],
            output: success.processed != nil ? success.finalText : nil,
            label: success.historyLabel
        )
        handOffRecording(of: success)
    }

    /// The entry is written, so its audio can sit beside it.
    private func handOffRecording(of success: RecordingRunSuccess) {
        guard let url = success.recordingURL else { return }
        guard let recordingStore else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        Task { await recordingStore.take(url, for: success.conversationID) }
    }
}
