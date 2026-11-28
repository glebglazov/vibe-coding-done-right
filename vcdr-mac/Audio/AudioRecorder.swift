import Foundation
import AVFoundation
import OSLog

/// Why `startRecording` did not start a recording. Named so the hotkey path can
/// tell the one cause the user can fix — a missing permission — from every
/// other way the microphone can fail to come up.
enum RecordingStartFailure: Error, Equatable {
    case microphonePermissionDenied
    case unknown

    /// What the user reads on the capture pill.
    var message: String {
        switch self {
        case .microphonePermissionDenied:
            "Microphone access is off. Grant it in System Settings → Privacy & Security → Microphone."
        case .unknown:
            "The microphone could not be started. Try again in a moment."
        }
    }
}

@MainActor
@Observable
final class AudioRecorder: AudioRecording {
    /// Rolling buffer of recent audio level samples (0.0–1.0), one per meter tick.
    /// Oldest sample at index 0, newest at the end. Used by the waveform visualizer
    /// so each bar reflects a different point in time.
    private(set) var audioLevels: [Float] = Array(repeating: 0, count: levelSampleCount)

    /// One recording a start began. Each has its own microphone and level
    /// meter, so a second start cannot take over the first one's.
    private struct LiveRecording {
        let url: URL
        /// Nil for a DEBUG test file, which records nothing.
        let microphone: MicrophoneCapture?
        let levelMeter: Task<Void, Never>?
    }

    @ObservationIgnored var onRecordingLost: (@MainActor (RecordingHandle) -> Void)?

    @ObservationIgnored private var live: [RecordingHandle: LiveRecording] = [:]
    /// The live recording the waveform shows.
    @ObservationIgnored private var metered: RecordingHandle?

    #if DEBUG
    /// When set, startRecording() copies this file instead of using the real microphone.
    var testAudioFileURL: URL?
    #endif

    // MARK: - Constants

    /// Number of audio level samples kept for the waveform display
    static let levelSampleCount = 5
    /// How fast the displayed level drops when audio quiets down (0 = instant, 1 = no decay)
    private static let levelDecayFactor: Float = 0.3
    /// How often audio levels are sampled for the waveform display
    private static let levelSampleInterval: Duration = .milliseconds(50)

    nonisolated func requestMicrophonePermission() async -> Bool {
        await withCheckedContinuation { continuation in
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized:
                continuation.resume(returning: true)
            case .denied, .restricted:
                continuation.resume(returning: false)
            case .notDetermined:
                AVCaptureDevice.requestAccess(for: .audio) { granted in
                    continuation.resume(returning: granted)
                }
            @unknown default:
                continuation.resume(returning: false)
            }
        }
    }

    /// Starts recording from the input with `deviceUID`, or from the Mac's
    /// default input when it is nil or not found. The Mac's default input is
    /// never changed.
    func startRecording(deviceUID: String?) async -> Result<RecordingHandle, RecordingStartFailure> {
        #if DEBUG
        if let testURL = testAudioFileURL {
            return startTestRecording(sourceURL: testURL)
        }
        #endif

        guard await requestMicrophonePermission() else {
            Logger.recording.warning("Microphone permission denied")
            return .failure(.microphonePermissionDenied)
        }

        let tempDir = FileManager.default.temporaryDirectory
        let audioFile = tempDir.appendingPathComponent("vcdr_recording_\(UUID().uuidString).wav")
        let startedAt = ContinuousClock.now

        let handle = RecordingHandle()
        do {
            let microphone = try await withThrowingBlockingTask(qos: .userInitiated) {
                try MicrophoneCapture.start(deviceUID: deviceUID, writingTo: audioFile, startedAt: startedAt) { [weak self] in
                    Task { @MainActor in self?.recordingLost(handle) }
                }
            }
            live[handle] = LiveRecording(
                url: audioFile,
                microphone: microphone,
                levelMeter: meterLevels(of: handle, writer: microphone.writer)
            )
            Logger.recording.info("Recording started: \(audioFile.lastPathComponent)")
            return .success(handle)
        } catch {
            try? FileManager.default.removeItem(at: audioFile)
            Logger.recording.error("Recording setup failed: \(error)")
            return .failure(.unknown)
        }
    }

    func stop(_ handle: RecordingHandle) async -> URL? {
        guard let recording = live.removeValue(forKey: handle) else { return nil }

        recording.levelMeter?.cancel()
        if metered == handle {
            metered = nil
            audioLevels = Array(repeating: 0, count: Self.levelSampleCount)
        }
        await recording.microphone?.stop()
        Logger.recording.info("Recording stopped: \(recording.url.lastPathComponent)")
        return recording.url
    }

    private func recordingLost(_ handle: RecordingHandle) {
        guard live[handle] != nil else { return }
        onRecordingLost?(handle)
    }

    func showLevels(of handle: RecordingHandle) {
        guard live[handle] != nil else { return }
        metered = handle
    }

    /// Feeds the waveform while this recording is the one it shows. Ends when
    /// the recording stops.
    private func meterLevels(of handle: RecordingHandle, writer: RecordingFileWriter) -> Task<Void, Never> {
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.levelSampleInterval)
                guard let self else { return }
                guard self.metered == handle else { continue }
                let level = writer.level
                // Fast attack, quick decay: jump to new level immediately when louder,
                // but decay exponentially when quieter so bars drop fast after speech
                let previous = self.audioLevels.last ?? 0
                let smoothed = level >= previous ? level : previous * Self.levelDecayFactor + level * (1 - Self.levelDecayFactor)
                self.audioLevels.removeFirst()
                self.audioLevels.append(smoothed)
            }
        }
    }

    #if DEBUG
    // MARK: - Test Mode

    private func startTestRecording(sourceURL: URL) -> Result<RecordingHandle, RecordingStartFailure> {
        let tempDir = FileManager.default.temporaryDirectory
        let tempFile = tempDir.appendingPathComponent("vcdr_test_\(UUID().uuidString).wav")
        do {
            try FileManager.default.copyItem(at: sourceURL, to: tempFile)
        } catch {
            Logger.recording.error("Failed to copy test audio file: \(error)")
            return .failure(.unknown)
        }
        let handle = RecordingHandle()
        live[handle] = LiveRecording(
            url: tempFile,
            microphone: nil,
            levelMeter: nil
        )
        Logger.recording.info("Test recording started with: \(sourceURL.lastPathComponent)")
        return .success(handle)
    }
    #endif
}
