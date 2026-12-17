import Foundation
import Observation
import OSLog

/// The Recording Store in a folder of the app's local storage root
/// (`Recordings/`, next to the models), never in the iCloud container. The
/// switch and the cap are per device, in `UserDefaults`.
///
/// The in-memory `recordings` is the truth the app reads; the folder follows
/// it. File work runs on one serial queue, so it lands on disk in the order
/// the store decided it.
@MainActor
@Observable
final class FileRecordingStore: RecordingStore {
    // MARK: - Constants

    static let folderName = "Recordings"
    private enum Keys {
        static let isEnabled = "recordingStore.isEnabled"
        static let cap = "recordingStore.cap"
    }

    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Keys.isEnabled)
            Logger.recordings.info("Keep recent recordings: \(isEnabled ? "on" : "off")")
        }
    }

    var cap: RecordingStoreCap {
        didSet {
            defaults.set(cap.rawValue, forKey: Keys.cap)
            Task { await applyRollingDeletion() }
        }
    }

    private(set) var recordings: [UUID: StoredRecording] = [:]

    var summary: RecordingStoreSummary {
        RecordingStoreSummary(recordings: recordings.values, cap: cap)
    }

    var directory: URL { folder.url }

    @ObservationIgnored private let folder: RecordingDirectory
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let queue = DispatchQueue(label: "vcdr.recording-store", qos: .utility)

    init(directory: URL, defaults: UserDefaults) {
        self.folder = RecordingDirectory(url: directory)
        self.defaults = defaults
        self.isEnabled = defaults.bool(forKey: Keys.isEnabled)
        self.cap = defaults.string(forKey: Keys.cap).flatMap(RecordingStoreCap.init(rawValue:)) ?? .default
    }

    /// The store in `<local storage root>/Recordings`.
    convenience init(storageRoot: URL, defaults: UserDefaults) {
        self.init(directory: storageRoot.appendingPathComponent(Self.folderName), defaults: defaults)
    }

    /// Reads what an earlier launch stored. Recordings taken before it
    /// finishes stay.
    func load() async {
        let found = await onQueue { [folder] in folder.scan() }
        for recording in found where recordings[recording.id] == nil {
            recordings[recording.id] = recording
        }
        Logger.recordings.info("Recording Store holds \(recordings.count) recordings")
    }

    func take(_ audioURL: URL, for conversationID: UUID) async {
        guard isEnabled else {
            await onQueue { try? FileManager.default.removeItem(at: audioURL) }
            return
        }
        let stored: StoredRecording?
        do {
            stored = try await onQueue { [folder] in try folder.move(audioURL, to: conversationID) }
        } catch {
            Logger.recordings.error("Recording not stored: \(error)")
            await onQueue { try? FileManager.default.removeItem(at: audioURL) }
            return
        }
        guard var stored else { return }
        stored.isPinned = recordings[conversationID]?.isPinned ?? false
        recordings[conversationID] = stored
        await applyRollingDeletion()
    }

    func setPinned(_ isPinned: Bool, for conversationID: UUID) async {
        guard recordings[conversationID]?.isPinned == !isPinned else { return }
        recordings[conversationID]?.isPinned = isPinned
        await writePins()
        if !isPinned { await applyRollingDeletion() }
    }

    func delete(conversationID: UUID) async {
        guard let removed = recordings.removeValue(forKey: conversationID) else { return }
        await onQueue { [folder] in folder.remove([conversationID]) }
        if removed.isPinned { await writePins() }
    }

    func deleteAll() async {
        let ids = Array(recordings.keys)
        recordings.removeAll()
        await onQueue { [folder] in
            folder.remove(ids)
            try? folder.writePins([])
        }
        Logger.recordings.info("Deleted all \(ids.count) stored recordings")
    }

    // MARK: - Private

    private func applyRollingDeletion() async {
        let victims = RollingDeletion.victims(in: Array(recordings.values), cap: cap)
        guard !victims.isEmpty else { return }
        victims.forEach { recordings[$0] = nil }
        await onQueue { [folder] in folder.remove(victims) }
        Logger.recordings.info("Rolling deletion removed \(victims.count) recordings")
    }

    private func writePins() async {
        let pins = Set(recordings.values.filter(\.isPinned).map(\.id))
        do {
            try await onQueue { [folder] in try folder.writePins(pins) }
        } catch {
            Logger.recordings.error("Pins not saved: \(error)")
        }
    }

    private func onQueue<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withBlockingTask(on: queue, body)
    }

    private func onQueue<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        let result: Result<T, any Error> = await withBlockingTask(on: queue) { Result { try body() } }
        return try result.get()
    }
}
