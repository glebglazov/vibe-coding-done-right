import Foundation
import OSLog

extension CaptureSession {

    /// ⇧⎋ while recording. The session is idle when this returns, so the toggle
    /// starts a new run at once. The recording goes to the finalizer, which
    /// saves its verbatim words to History; the pill says so when it knows.
    func discardRecording() {
        guard case .recording(let run) = state else { return }

        let recording = run.stopRecording()
        let mode = settings.activeMode
        let effective = effectiveTranscription

        preparationNarrationTask?.cancel()
        preparationNarrationTask = nil
        recordingStartInstant = nil
        transition(to: .idle)
        overrides.clearAll()
        immediateActionTask?.cancel()
        immediateActionTask = nil
        panel.dismiss()
        emit(.discarded, finalText: nil, destinationID: nil, historyConversationID: nil)
        Logger.app.info("Recording discarded")

        guard let recording else {
            indicator.showDiscarded(savedToHistory: false)
            return
        }

        // The Mode may have changed since the recording started, to one whose
        // model nothing has prepared; the save waits for that model.
        prepareTranscription(effective.model)
        let capture = DiscardedCapture(
            conversationID: run.conversationID,
            recording: recording,
            provider: resolveTranscription(effective.model),
            transcriptionSettings: effective.settings,
            spellingHints: SpellingHints(substitutionStore.substitutions),
            choice: recordedOutputChoice(for: mode)
        )
        let finalization = discardedCaptures.finalize(capture)
        Task { @MainActor [weak self] in
            let outcome = await finalization.value
            self?.announce(outcome, of: run)
        }
    }

    /// The Mode and Style this run would have used, so a later "Process with
    /// AI" can use them too.
    func recordedOutputChoice(for mode: Mode) -> RecordedOutputChoice {
        let style = styleProvider()
        return RecordedOutputChoice(
            platform: .mac,
            modeID: mode.id.uuidString,
            styleID: style.id.uuidString,
            displayLabel: "\(mode.name) · \(style.name)"
        )
    }

    /// A run started since the Discard owns the pill, so the outcome of the
    /// old one is not shown over it.
    private func announce(_ outcome: DiscardOutcome, of run: CaptureRun) {
        guard case .idle = state, latestRun === run else { return }
        switch outcome {
        case .saved: indicator.showDiscarded(savedToHistory: true)
        case .nothingSaved: indicator.showDiscarded(savedToHistory: false)
        }
    }
}

extension CaptureSession {

    /// The app is about to quit. A recording ends as a Discard; a run past
    /// its recording finishes; a preview is saved as dismissed. Every way,
    /// the words reach History. Returns once they have, and every Discard so
    /// far is saved or dropped, so the process may go. The app bounds the
    /// wait with `AppDelegate.terminationHandOffTimeLimit`.
    func endForTermination() async {
        if case .recording = state {
            discardRecording()
        }
        await processingTask?.value
        await immediateActionTask?.value
        if case .awaitingPreview = state {
            dismissOverlay()
        }
        await discardedCaptures.awaitFinalizations()
    }
}
