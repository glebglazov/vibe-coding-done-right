import Foundation

extension CaptureSession {

    /// Where the session is, and the run it is on. Every phase that has a run
    /// carries it, so a phase without its run, or a run without its phase,
    /// cannot be written.
    enum State {
        case idle
        case preparing(CaptureRun)
        case recording(CaptureRun)
        case transcribing(CaptureRun)
        case executing(CaptureRun)
        case awaitingPreview(CaptureRun)
        case error(String)

        var run: CaptureRun? {
            switch self {
            case .preparing(let run), .recording(let run), .transcribing(let run),
                 .executing(let run), .awaitingPreview(let run):
                run
            case .idle, .error:
                nil
            }
        }

        var phase: Status.Phase {
            switch self {
            case .idle: .idle
            case .preparing: .preparingToRecord
            case .recording: .recording
            case .transcribing: .transcribing
            case .executing: .executing
            case .awaitingPreview: .awaitingPreview
            case .error(let message): .error(message)
            }
        }
    }

    /// The run in flight, if any.
    var run: CaptureRun? { state.run }

    /// A step that resumes after an await acts only while its run is this one.
    func isCurrent(_ run: CaptureRun) -> Bool {
        state.run === run
    }
}

extension CaptureSession.Status {

    /// The status callers see while the session is in `phase`.
    init(phase: Phase) {
        self.init(
            phase: phase,
            statusText: Self.text(for: phase),
            menuBarIcon: Self.icon(for: phase),
            canToggle: Self.allowsToggle(in: phase)
        )
    }

    private static func text(for phase: Phase) -> String {
        switch phase {
        case .idle: "Ready"
        case .preparingToRecord: "Starting..."
        case .recording: "Recording..."
        case .transcribing: "Transcribing..."
        case .awaitingPreview: "Confirm..."
        case .executing: "Executing..."
        case .error(let msg): "Error: \(msg)"
        }
    }

    private static func icon(for phase: Phase) -> String {
        switch phase {
        case .idle: "waveform.circle"
        case .preparingToRecord: "waveform.circle"
        case .recording: "waveform.circle.fill"
        case .transcribing, .executing: "ellipsis.circle"
        case .awaitingPreview: "eye.circle"
        case .error: "exclamationmark.circle"
        }
    }

    private static func allowsToggle(in phase: Phase) -> Bool {
        switch phase {
        case .idle, .preparingToRecord, .recording, .awaitingPreview, .error: true
        case .transcribing, .executing: false
        }
    }
}
