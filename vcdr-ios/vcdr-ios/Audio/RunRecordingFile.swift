import AVFoundation
import Foundation
import OSLog

/// The WAV of one Recording Run, written from the capture tap while the run
/// is Capturing. It lives in the temporary folder until History holds the
/// run's words: then the Recording Store takes it, and every other ending of
/// the run deletes it.
///
/// `append` runs on the audio render thread, the same way the Mac's
/// microphone feeds the same `RecordingFileWriter`.
nonisolated final class RunRecordingFile: Sendable {
    let url: URL
    private let writer: RecordingFileWriter

    init(conversationID: UUID, startedAt: ContinuousClock.Instant) throws {
        url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr-run-\(conversationID.uuidString)")
            .appendingPathExtension(RecordingDirectory.fileExtension)
        writer = try RecordingFileWriter(url: url, source: "microphone", startedAt: startedAt)
    }

    /// Writes one buffer. A buffer after `finish` is dropped.
    func append(_ buffer: AVAudioPCMBuffer) {
        writer.append(buffer)
    }

    /// Writes what the converter holds and closes the file, on a GCD thread.
    func finish() async {
        await withBlockingTask(qos: .utility) { [writer] in writer.finish() }
    }

    /// Closes and deletes the file, on a GCD thread. Safe to call twice.
    func delete() async {
        await withBlockingTask(qos: .utility) { [writer, url] in
            writer.finish()
            try? FileManager.default.removeItem(at: url)
        }
    }
}

/// Where a run gets the file it records into. Nil means this run keeps no
/// audio.
@MainActor
protocol RunRecordingFiles: AnyObject {
    func open(for conversationID: UUID) async -> RunRecordingFile?
}

/// Opens a file only while "Keep recent recordings" is on, so the switch off
/// costs no disk and no conversion.
@MainActor
final class StoreRunRecordingFiles: RunRecordingFiles {
    private let store: any RecordingStore

    init(store: any RecordingStore) {
        self.store = store
    }

    func open(for conversationID: UUID) async -> RunRecordingFile? {
        guard store.isEnabled else { return nil }
        let startedAt = ContinuousClock.now
        do {
            return try await withThrowingBlockingTask(qos: .userInitiated) {
                try RunRecordingFile(conversationID: conversationID, startedAt: startedAt)
            }
        } catch {
            Logger.recordings.error("Run recording file not opened: \(error)")
            return nil
        }
    }
}
