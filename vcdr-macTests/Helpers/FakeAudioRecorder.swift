import Foundation
@testable import vcdr_mac

/// A recorder the test controls. Each start copies a test WAV into a file of
/// its own; a start can be held open until the test releases it; and the test
/// can see which recordings were started and never stopped.
@MainActor
final class FakeAudioRecorder: AudioRecording {

    var audioLevels: [Float] = []

    /// Every start fails with this reason, the way a denied microphone would,
    /// without a real permission grant in the test host.
    var startFailure: RecordingStartFailure?

    /// While true, each start waits until `releaseStart(_:)`, the way a slow
    /// microphone start does.
    var holdsStartsOpen = false

    /// The file of each start, in the order the starts began.
    private(set) var startedFiles: [URL] = []

    /// The files of recordings that started and were never stopped.
    private(set) var liveFiles: [URL] = []

    /// Starts waiting to be released, by their index in `startedFiles`.
    private var heldStarts: [Int: CheckedContinuation<Void, Never>] = [:]
    var heldStartCount: Int { heldStarts.count }

    private let sourceURL: URL
    /// The one recording `stopRecording()` acts on, overwritten by each start
    /// that finishes, as `AudioRecorder` does.
    private var current: URL?

    init(sourceURL: URL) {
        self.sourceURL = sourceURL
    }

    func startRecording(deviceUID: String?) async -> Result<Void, RecordingStartFailure> {
        if let startFailure { return .failure(startFailure) }
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr_fake_\(UUID().uuidString).wav")
        guard (try? FileManager.default.copyItem(at: sourceURL, to: file)) != nil else {
            return .failure(.unknown)
        }
        let index = startedFiles.count
        startedFiles.append(file)
        if holdsStartsOpen {
            await withCheckedContinuation { heldStarts[index] = $0 }
        }
        liveFiles.append(file)
        current = file
        return .success(())
    }

    func stopRecording() -> URL? {
        guard let current else { return nil }
        self.current = nil
        liveFiles.removeAll { $0 == current }
        return current
    }

    /// Lets the start with this index in `startedFiles` finish.
    func releaseStart(_ index: Int) {
        heldStarts.removeValue(forKey: index)?.resume()
    }

    /// Loses every recording, the way a recorder that captured nothing would
    /// leave them: a later stop finds no audio.
    func dropRecordings() {
        current = nil
        liveFiles = []
    }
}

/// A Cursor Context reader that holds every read open until the test releases
/// it, the way a slow Accessibility round trip does.
actor HeldCursorContextReader: CursorContextReading {

    private var heldReads: [CheckedContinuation<Void, Never>] = []
    private var isReleased = false

    var heldReadCount: Int { heldReads.count }

    func read(bundleIdentifier: String?, pid: pid_t?) async -> CursorContext? {
        if !isReleased {
            await withCheckedContinuation { heldReads.append($0) }
        }
        return nil
    }

    func release() {
        isReleased = true
        heldReads.forEach { $0.resume() }
        heldReads = []
    }
}
