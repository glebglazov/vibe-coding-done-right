import AVFoundation
import CoreAudio
import Foundation
import OSLog

/// Why the microphone could not start.
enum MicrophoneCaptureError: Error {
    /// The engine sees no input: no device, or one with no channels.
    case noInput
}

/// One recording's microphone: an `AVAudioEngine` of its own, its input unit
/// bound to the preferred device, its tap feeding a `RecordingFileWriter`.
///
/// Binding the engine's own input unit, instead of the Mac's default input,
/// leaves Zoom, Teams and FaceTime on the microphone they use, and leaves
/// nothing to put back after a stop or a crash.
nonisolated final class MicrophoneCapture: @unchecked Sendable {

    // MARK: - Constants

    /// Frames per tap buffer, about 100 ms at 44.1–48 kHz.
    private static let tapBufferSize: AVAudioFrameCount = 4096

    let writer: RecordingFileWriter
    private let engine: AVAudioEngine
    /// Called on `control` when a restart fails and the engine stays stopped.
    private let onLost: @Sendable () -> Void
    /// Runs a restart after a configuration change and the stop one at a
    /// time, so a restart can never bring the engine back after a stop.
    private let control = DispatchQueue(label: "vcdr.microphone-capture")
    /// Read and written on `control` only.
    private var isStopped = false
    private var configurationObserver: (any NSObjectProtocol)?

    private init(engine: AVAudioEngine, writer: RecordingFileWriter, onLost: @escaping @Sendable () -> Void) {
        self.engine = engine
        self.writer = writer
        self.onLost = onLost
    }

    /// Starts recording into `url` from the device with `deviceUID`, or from
    /// the Mac's default input when there is none or it cannot be found.
    /// `onLost` hears that the microphone stopped capturing before `stop()`.
    ///
    /// Blocks for up to seconds: the first `inputNode` access sets up the
    /// input unit and `start()` waits on the audio hardware. Call it through
    /// `withThrowingBlockingTask` (ADR-0003).
    static func start(
        deviceUID: String?,
        writingTo url: URL,
        startedAt: ContinuousClock.Instant,
        onLost: @escaping @Sendable () -> Void
    ) throws -> MicrophoneCapture {
        let engine = AVAudioEngine()
        guard let inputUnit = engine.inputNode.audioUnit else { throw MicrophoneCaptureError.noInput }
        if let deviceUID {
            bind(inputUnit, toDeviceUID: deviceUID)
        }
        let source = describeDevice(of: inputUnit)
        let writer = try RecordingFileWriter(url: url, source: source, startedAt: startedAt)
        let capture = MicrophoneCapture(engine: engine, writer: writer, onLost: onLost)
        try capture.startEngine()
        capture.observeConfigurationChanges()
        Logger.recording.info("Microphone started on \(source)")
        return capture
    }

    /// Stops the engine and closes the file. The file is complete when this
    /// returns. Later calls change nothing.
    ///
    /// Runs on `control`, after a restart already queued there, which can
    /// block for seconds in `engine.start()` (ADR-0003).
    func stop() async {
        await withBlockingTask(on: control) { [self] in
            guard !isStopped else { return }
            isStopped = true
            if let configurationObserver {
                NotificationCenter.default.removeObserver(configurationObserver)
            }
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            writer.finish()
        }
    }

    // MARK: - Engine

    private func startEngine() throws {
        let format = engine.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw MicrophoneCaptureError.noInput }
        let writer = self.writer
        // No format: the tap takes the node's own. A format read a moment
        // earlier can be stale after a configuration change, and a tap whose
        // format does not match raises an exception Swift cannot catch.
        engine.inputNode.installTap(onBus: 0, bufferSize: Self.tapBufferSize, format: nil) { buffer, _ in
            writer.append(buffer)
        }
        do {
            try engine.start()
        } catch {
            engine.inputNode.removeTap(onBus: 0)
            throw error
        }
    }

    /// The engine stops itself when the device's format or the route
    /// changes. It restarts with the new format; the writer's converter
    /// follows the new format, so the file stays one valid recording.
    private func observeConfigurationChanges() {
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.control.async { self.restartAfterConfigurationChange() }
        }
    }

    private func restartAfterConfigurationChange() {
        guard !isStopped else { return }
        let source = engine.inputNode.audioUnit.map(Self.describeDevice) ?? "an unknown device"
        Logger.recording.warning("Audio configuration changed during a recording, restarting on \(source)")
        engine.inputNode.removeTap(onBus: 0)
        do {
            try startEngine()
        } catch {
            Logger.recording.error("Microphone did not restart after a configuration change: \(error)")
            onLost()
        }
    }

    // MARK: - Device

    private static func bind(_ inputUnit: AudioUnit, toDeviceUID deviceUID: String) {
        guard let device = CoreAudioHelpers.deviceID(forUID: deviceUID) else {
            Logger.recording.warning("Preferred input \(deviceUID) not found, recording from the default input")
            return
        }
        let status = CoreAudioHelpers.bind(inputUnit, to: device)
        if status != noErr {
            Logger.recording.warning("Could not bind the preferred input \(deviceUID) (\(status)), recording from the default input")
        }
    }

    private static func describeDevice(of inputUnit: AudioUnit) -> String {
        guard let device = CoreAudioHelpers.boundDevice(of: inputUnit) else { return "an unknown device" }
        let name = CoreAudioHelpers.name(of: device) ?? "unnamed"
        return "\(name) (device \(device))"
    }
}
