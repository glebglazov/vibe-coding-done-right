import Foundation

/// One recording a start began. Stop acts on the handle, so a start that
/// finishes late can only ever stop its own recording.
struct RecordingHandle: Hashable, Sendable {
    let id = UUID()
}

/// What a Capture Session records through. A protocol so a test can hold a
/// start open and release it, which the microphone cannot do on demand.
@MainActor
protocol AudioRecording: AnyObject {
    /// Recent level samples (0.0–1.0) of the newest live recording, oldest
    /// first, for the waveform.
    var audioLevels: [Float] { get }

    func startRecording(deviceUID: String?) async -> Result<RecordingHandle, RecordingStartFailure>

    /// Stops the recording and returns its file once the file is complete. A
    /// handle that is not live returns nil and changes nothing.
    func stop(_ handle: RecordingHandle) async -> URL?
}
