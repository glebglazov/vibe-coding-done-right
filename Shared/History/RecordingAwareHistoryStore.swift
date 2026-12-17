import Foundation
import Observation

/// The History the app's screens and pipelines write through: every History
/// operation, plus the rule that a History entry the user deletes takes its
/// stored recording with it, pinned or not.
///
/// Reads go straight to the wrapped store, so a view that reads through this
/// type observes the wrapped store's state.
@MainActor
@Observable
final class RecordingAwareHistoryStore: HistoryStore {
    @ObservationIgnored private let history: any HistoryStore
    @ObservationIgnored private let recordingStore: any RecordingStore

    init(history: any HistoryStore, recordingStore: any RecordingStore) {
        self.history = history
        self.recordingStore = recordingStore
    }

    var conversations: [Conversation] { history.conversations }
    var latestConversation: Conversation? { history.latestConversation }
    var hasMorePages: Bool { history.hasMorePages }
    var discardedCount: Int { history.discardedCount }

    var filter: HistoryFilter {
        get { history.filter }
        set { history.filter = newValue }
    }

    func record(conversationID: UUID, inputSegments: [InputSegment], output: String?, label: String?) {
        history.record(conversationID: conversationID, inputSegments: inputSegments, output: output, label: label)
    }

    func recordDiscarded(conversationID: UUID, inputSegments: [InputSegment], choice: RecordedOutputChoice) {
        history.recordDiscarded(conversationID: conversationID, inputSegments: inputSegments, choice: choice)
    }

    func resolveDiscarded(conversationID: UUID, output: String, label: String?) {
        history.resolveDiscarded(conversationID: conversationID, output: output, label: label)
    }

    func removeConversation(id: UUID) {
        history.removeConversation(id: id)
        Task { await recordingStore.delete(conversationID: id) }
    }

    /// Clears History, and with it every stored recording: a recording with
    /// no History entry has no raw text to test a model against.
    func clearAll() {
        history.clearAll()
        Task { await recordingStore.deleteAll() }
    }

    func loadNextPage() {
        history.loadNextPage()
    }
}
