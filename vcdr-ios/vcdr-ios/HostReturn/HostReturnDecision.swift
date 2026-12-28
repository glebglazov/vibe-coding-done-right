import Foundation

/// The Recording Run as one Host Return attempt sees it.
nonisolated enum HostReturnRunProgress: String, Sendable {
    case arming
    case capturing
    /// The user stopped or cancelled, or the run failed to start.
    case ended
}

/// How one Host Return attempt ended.
nonisolated enum HostReturnOutcome: String, Sendable {
    case returned
    case openFailed
    /// The keyboard could not name the Host App.
    case hostUnknown
    /// `HostReturnURLs` has no entry for the Host App.
    case noURL
    case notCapturing
    case runEnded
}

nonisolated struct HostReturnInputs: Equatable, Sendable {
    let run: HostReturnRunProgress
    let deadlinePassed: Bool
}

nonisolated enum HostReturnStep: Equatable, Sendable {
    case wait
    case open
    case stay(HostReturnOutcome)
}

nonisolated enum HostReturnDecision {
    // MARK: - Constants

    /// Bounds the wait for Capturing, measured from the deep link's arrival.
    /// A user who has been on the recording page longer stays on it.
    static let deadline: Duration = .milliseconds(2500)

    // MARK: - Decision

    /// The app leaves only once audio flows, because starting audio from the
    /// background can fail.
    static func step(for inputs: HostReturnInputs) -> HostReturnStep {
        switch inputs.run {
        case .ended: .stay(.runEnded)
        case .capturing: .open
        case .arming: inputs.deadlinePassed ? .stay(.notCapturing) : .wait
        }
    }
}
