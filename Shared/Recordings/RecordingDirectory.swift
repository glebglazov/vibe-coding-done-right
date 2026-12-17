import AVFoundation
import Foundation

/// The Recording Store's folder on disk: one `<conversation id>.wav` per
/// recording, and `pinned.json`, the sidecar that lists the pinned ids. Every
/// call blocks on the file system, so the store runs them on its own queue.
nonisolated struct RecordingDirectory: Sendable {
    // MARK: - Constants

    static let fileExtension = "wav"
    static let pinsFileName = "pinned.json"

    let url: URL

    func fileURL(for id: UUID) -> URL {
        url.appendingPathComponent(id.uuidString).appendingPathExtension(Self.fileExtension)
    }

    /// Creates the folder and keeps it out of device backups: the recordings
    /// are a local test set, not user data to restore.
    func ensureExists() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        var folder = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
    }

    /// Every recording in the folder. A file not named by a UUID is not one.
    func scan() -> [StoredRecording] {
        let pins = readPins()
        let files = (try? FileManager.default.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.fileSizeKey, .creationDateKey]
        )) ?? []
        return files.compactMap { file in
            guard file.pathExtension == Self.fileExtension,
                  let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent)
            else { return nil }
            return recording(at: file, id: id, isPinned: pins.contains(id))
        }
    }

    /// Moves a finished recording in under `id`, replacing an earlier file of
    /// the same entry.
    func move(_ source: URL, to id: UUID) throws -> StoredRecording? {
        try ensureExists()
        let destination = fileURL(for: id)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: source, to: destination)
        guard let stored = recording(at: destination, id: id, isPinned: false) else {
            try? FileManager.default.removeItem(at: destination)
            return nil
        }
        return stored
    }

    func remove(_ ids: some Sequence<UUID>) {
        for id in ids {
            try? FileManager.default.removeItem(at: fileURL(for: id))
        }
    }

    /// Every recording and the pins, including files the store never read.
    func removeAll() {
        let files = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == Self.fileExtension || file.lastPathComponent == Self.pinsFileName {
            try? FileManager.default.removeItem(at: file)
        }
    }

    func writePins(_ pins: Set<UUID>) throws {
        try ensureExists()
        let data = try JSONEncoder().encode(pins.map(\.uuidString).sorted())
        try data.write(to: url.appendingPathComponent(Self.pinsFileName), options: .atomic)
    }

    // MARK: - Private

    private func readPins() -> Set<UUID> {
        guard let data = try? Data(contentsOf: url.appendingPathComponent(Self.pinsFileName)),
              let strings = try? JSONDecoder().decode([String].self, from: data)
        else { return [] }
        return Set(strings.compactMap(UUID.init(uuidString:)))
    }

    private func recording(at file: URL, id: UUID, isPinned: Bool) -> StoredRecording? {
        guard let values = try? file.resourceValues(forKeys: [.fileSizeKey, .creationDateKey]),
              let size = values.fileSize
        else { return nil }
        return StoredRecording(
            id: id,
            url: file,
            byteCount: Int64(size),
            duration: Self.duration(of: file),
            storedAt: values.creationDate ?? .distantPast,
            isPinned: isPinned
        )
    }

    /// Read from the WAV header, so it is right for any sample rate.
    private static func duration(of file: URL) -> Duration {
        guard let audio = try? AVAudioFile(forReading: file),
              audio.fileFormat.sampleRate > 0
        else { return .zero }
        return .seconds(Double(audio.length) / audio.fileFormat.sampleRate)
    }
}
