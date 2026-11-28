import Foundation
@testable import vcdr_mac

/// A recorder the test controls. Each start copies a test WAV into a file of
/// its own; a start can be held open until the test releases it; and the test
/// can see which recordings were started and never stopped.
@MainActor
final class FakeAudioRecorder: AudioRecording {

    var audioLevels: [Float] = []
    var onRecordingLost: (@MainActor (RecordingHandle) -> Void)?

    /// Every start fails with this reason, the way a denied microphone would,
    /// without a real permission grant in the test host.
    var startFailure: RecordingStartFailure?

    /// While true, each start waits until `releaseStart(_:)`, the way a slow
    /// microphone start does.
    var holdsStartsOpen = false

    /// The file of each start, in the order the starts began.
    private(set) var startedFiles: [URL] = []

    /// The files of recordings that started and were never stopped.
    var liveFiles: [URL] { startedFiles.filter { live.values.contains($0) } }
    private var live: [RecordingHandle: URL] = [:]

    /// The file of the recording the waveform shows, until it stops.
    var meteredFile: URL? { metered.flatMap { live[$0] } }
    private var metered: RecordingHandle?

    /// Starts waiting to be released, by their index in `startedFiles`.
    private var heldStarts: [Int: CheckedContinuation<Void, Never>] = [:]
    var heldStartCount: Int { heldStarts.count }

    private let sourceURL: URL

    init(sourceURL: URL) {
        self.sourceURL = sourceURL
    }

    func startRecording(deviceUID: String?) async -> Result<RecordingHandle, RecordingStartFailure> {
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
        let handle = RecordingHandle()
        live[handle] = file
        return .success(handle)
    }

    /// While true, each stop waits until `releaseStops()`, the way a stop
    /// behind a slow microphone restart does.
    var holdsStopsOpen = false
    private var heldStops: [CheckedContinuation<Void, Never>] = []
    var heldStopCount: Int { heldStops.count }

    func stop(_ handle: RecordingHandle) async -> URL? {
        guard let file = live.removeValue(forKey: handle) else { return nil }
        if metered == handle { metered = nil }
        if holdsStopsOpen {
            await withCheckedContinuation { heldStops.append($0) }
        }
        return file
    }

    /// Lets every held stop finish.
    func releaseStops() {
        heldStops.forEach { $0.resume() }
        heldStops = []
    }

    func showLevels(of handle: RecordingHandle) {
        guard live[handle] != nil else { return }
        metered = handle
    }

    /// Lets the start with this index in `startedFiles` finish.
    func releaseStart(_ index: Int) {
        heldStarts.removeValue(forKey: index)?.resume()
    }

    /// Every live recording stops capturing, the way one does when the
    /// microphone does not come back after a configuration change.
    func loseLiveRecordings() {
        live.keys.forEach { onRecordingLost?($0) }
    }

    /// Loses every recording, the way a recorder that captured nothing would
    /// leave them: a later stop finds no audio.
    func dropRecordings() {
        live = [:]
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
