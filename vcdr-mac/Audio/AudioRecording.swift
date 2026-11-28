import Foundation

/// What a Capture Session records through. A protocol so a test can hold a
/// start open and release it, which the microphone cannot do on demand.
@MainActor
protocol AudioRecording: AnyObject {
    /// Recent level samples (0.0–1.0) of the recording in progress, oldest
    /// first, for the waveform.
    var audioLevels: [Float] { get }

    func startRecording(deviceUID: String?) async -> Result<Void, RecordingStartFailure>

    /// Stops the recording and returns its file, or nil when nothing records.
    func stopRecording() -> URL?
}
