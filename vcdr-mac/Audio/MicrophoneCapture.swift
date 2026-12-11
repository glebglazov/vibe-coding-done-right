import AVFoundation
import CoreAudio
import Foundation
import OSLog

/// Why the microphone could not start.
enum MicrophoneCaptureError: Error {
    /// The Mac has no input device.
    case noInput
}

/// One recording's microphone: an input unit of its own, bound to the
/// preferred device, feeding a `RecordingFileWriter`.
///
/// Binding a unit of its own, instead of the Mac's default input, leaves
/// Zoom, Teams and FaceTime on the microphone they use, and leaves nothing
/// to put back after a stop or a crash.
nonisolated final class MicrophoneCapture: @unchecked Sendable {
    let writer: RecordingFileWriter
    private let input: HALInputUnit
    /// Called on `control` when a restart fails or the device goes away.
    private let onLost: @Sendable () -> Void
    /// Runs a restart after a format change and the stop one at a time, so
    /// a restart can never bring the unit back after a stop.
    private let control = DispatchQueue(label: "vcdr.microphone-capture")
    /// Read and written on `control` only.
    private var isStopped = false

    private init(input: HALInputUnit, writer: RecordingFileWriter, onLost: @escaping @Sendable () -> Void) {
        self.input = input
        self.writer = writer
        self.onLost = onLost
    }

    /// Starts recording into `url` from the device with `deviceUID`, or from
    /// the Mac's default input when there is none or it cannot be found.
    /// `onLost` hears that the microphone stopped capturing before `stop()`.
    ///
    /// Blocks for up to seconds while the audio hardware starts. Call it
    /// through `withThrowingBlockingTask` (ADR-0003).
    static func start(
        deviceUID: String?,
        writingTo url: URL,
        startedAt: ContinuousClock.Instant,
        onLost: @escaping @Sendable () -> Void
    ) throws -> MicrophoneCapture {
        guard let device = resolveDevice(deviceUID) else { throw MicrophoneCaptureError.noInput }
        let source = describe(device)
        let writer = try RecordingFileWriter(url: url, source: source, startedAt: startedAt)
        let input = try HALInputUnit(device: device) { buffer in writer.append(buffer) }
        try input.start()
        let capture = MicrophoneCapture(input: input, writer: writer, onLost: onLost)
        capture.observeDevice()
        Logger.recording.info("Microphone started on \(source)")
        return capture
    }

    /// Stops the unit and closes the file. The file is complete when this
    /// returns. Later calls change nothing.
    ///
    /// Runs on `control`, after a restart already queued there, which can
    /// block for seconds while the hardware starts (ADR-0003).
    func stop() async {
        await withBlockingTask(on: control) { [self] in
            guard !isStopped else { return }
            isStopped = true
            input.close()
            writer.finish()
        }
    }

    // MARK: - Device changes

    /// The unit keeps the format it started with. When the device changes
    /// format, it restarts with the new one; the writer's converter follows
    /// the new format, so the file stays one valid recording.
    private func observeDevice() {
        input.observe(
            on: control,
            formatChanged: { [weak self] in self?.restartAfterFormatChange() },
            deviceLost: { [weak self] in self?.deviceLost() }
        )
    }

    private func restartAfterFormatChange() {
        guard !isStopped, input.deviceFormatChanged() else { return }
        Logger.recording.warning("Input format changed during a recording, restarting on \(Self.describe(input.device))")
        do {
            try input.restart()
        } catch {
            Logger.recording.error("Microphone did not restart after a format change: \(error)")
            onLost()
        }
    }

    private func deviceLost() {
        guard !isStopped else { return }
        Logger.recording.error("Input device \(Self.describe(input.device)) went away during a recording")
        onLost()
    }

    // MARK: - Device

    private static func resolveDevice(_ deviceUID: String?) -> AudioDeviceID? {
        if let deviceUID {
            if let device = CoreAudioHelpers.deviceID(forUID: deviceUID) { return device }
            Logger.recording.warning("Preferred input \(deviceUID) not found, recording from the default input")
        }
        return CoreAudioHelpers.defaultInputDevice()
    }

    private static func describe(_ device: AudioDeviceID) -> String {
        let name = CoreAudioHelpers.name(of: device) ?? "unnamed"
        return "\(name) (device \(device))"
    }
}
