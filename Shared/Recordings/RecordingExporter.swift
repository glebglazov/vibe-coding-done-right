import Foundation
import OSLog

/// Makes "Export All Recordings": one zip of every `<entry id>.wav` that has
/// a History entry, and `manifest.jsonl` beside them.
nonisolated struct RecordingExporter: Sendable {
    enum ExportError: Error {
        case nothingToExport
        case archiveNotMade
    }

    // MARK: - Constants

    static let archiveName = "VCDR Recordings.zip"

    /// Zips `recordings` with their manifest into a new file inside a folder
    /// of its own in the temporary directory, and returns its URL. The caller
    /// deletes `url.deletingLastPathComponent()` once the share sheet is done.
    /// Blocks on the file system: call it from a blocking task.
    static func makeArchive(rows: [RecordingExportRow], recordings: [UUID: StoredRecording]) throws -> URL {
        guard !rows.isEmpty else { throw ExportError.nothingToExport }
        let fileManager = FileManager.default
        let work = fileManager.temporaryDirectory.appendingPathComponent("vcdr-export-\(UUID().uuidString)")
        let staging = work.appendingPathComponent("VCDR Recordings")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: true)
        do {
            for row in rows {
                guard let recording = recordings[row.id] else { continue }
                let name = "\(row.id.uuidString).\(RecordingDirectory.fileExtension)"
                try fileManager.copyItem(at: recording.url, to: staging.appendingPathComponent(name))
            }
            try RecordingExportManifest.jsonl(for: rows)
                .write(to: staging.appendingPathComponent(RecordingExportManifest.fileName))
            let archive = work.appendingPathComponent(archiveName)
            try zip(folder: staging, to: archive)
            try fileManager.removeItem(at: staging)
            return archive
        } catch {
            try? fileManager.removeItem(at: work)
            throw error
        }
    }

    /// The system zips a folder read with `.forUploading`, into a temporary
    /// file that lives only inside the accessor, so the file is copied out.
    private static func zip(folder: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: (any Error)?
        NSFileCoordinator().coordinate(
            readingItemAt: folder,
            options: .forUploading,
            error: &coordinationError
        ) { zipped in
            do {
                try FileManager.default.copyItem(at: zipped, to: destination)
            } catch {
                copyError = error
            }
        }
        if let error = coordinationError ?? copyError.map({ $0 as NSError }) {
            Logger.recordings.error("Export archive not made: \(error)")
            throw ExportError.archiveNotMade
        }
    }
}
