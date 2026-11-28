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
    /// Recent level samples (0.0–1.0) of the recording `showLevels(of:)`
    /// named, oldest first, for the waveform. Flat while there is none.
    var audioLevels: [Float] { get }

    /// Hears that a live recording stopped capturing on its own. Its file
    /// still holds what came before; a stop hands it over as usual.
    var onRecordingLost: (@MainActor (RecordingHandle) -> Void)? { get set }

    func startRecording(deviceUID: String?) async -> Result<RecordingHandle, RecordingStartFailure>

    /// Makes the waveform show this recording until it stops.
    func showLevels(of handle: RecordingHandle)

    /// Stops the recording and returns its file once the file is complete. A
    /// handle that is not live returns nil and changes nothing.
    func stop(_ handle: RecordingHandle) async -> URL?
}
