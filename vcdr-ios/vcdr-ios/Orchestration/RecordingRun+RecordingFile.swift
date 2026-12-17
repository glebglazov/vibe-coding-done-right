import Foundation

/// The audio a run keeps for the Recording Store. Whoever is handed the run's
/// words takes the file: the History adapter for a success, the discarded-run
/// finalizer for a Discard. Every other ending of the run deletes it.
extension RecordingRun {
    /// Opens this run's file before capture starts. False when the run ended
    /// while the file opened; no capture was claimed then.
    func openRecordingFile() async -> Bool {
        let file = await recordingFiles?.open(for: conversationID)
        guard case .arming = phase else {
            await file?.delete()
            return false
        }
        recordingFile = file
        return true
    }

    /// Closes the audio file and deletes it unless someone is about to take
    /// it: the History adapter after a success, the discarded-run finalizer
    /// after a Discard. The file is closed before either hears of the end.
    func settleRecordingFile(for terminal: RecordingRunTerminalState) async {
        guard let file = recordingFile else { return }
        await file.finish()
        let isKept = switch terminal {
        case .success: true
        case .cancellation: isDiscarded
        case .emptyResult, .processingFailure: false
        }
        guard !isKept else { return }
        recordingFile = nil
        await file.delete()
    }
}
