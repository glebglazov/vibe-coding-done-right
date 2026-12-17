import Foundation
import Observation
import OSLog

/// "Export All Recordings…": builds the zip, then offers it for sharing. The
/// zip is deleted when the share sheet closes.
@MainActor
@Observable
final class RecordingsExportModel {
    enum State: Equatable {
        case idle
        case preparing
        case failed
    }

    private(set) var state: State = .idle
    /// Set when the archive is ready; the share sheet binds to it.
    var archive: SharedFile?

    private let store: any RecordingStore
    private let history: () -> (any ConversationReading)?

    init(store: any RecordingStore, history: @escaping () -> (any ConversationReading)?) {
        self.store = store
        self.history = history
    }

    func export() async {
        guard state != .preparing else { return }
        guard let history = history() else {
            state = .failed
            return
        }
        state = .preparing
        do {
            let url = try await RecordingExporter.makeArchive(of: store, history: history)
            archive = SharedFile(url: url)
            state = .idle
        } catch {
            Logger.recordings.error("Export of recordings failed: \(error)")
            state = .failed
        }
    }

    /// The share sheet closed: the zip and its folder are no longer needed.
    func finishSharing() {
        guard let file = archive else { return }
        archive = nil
        let folder = file.url.deletingLastPathComponent()
        Task { await withBlockingTask(qos: .utility) { try? FileManager.default.removeItem(at: folder) } }
    }
}
