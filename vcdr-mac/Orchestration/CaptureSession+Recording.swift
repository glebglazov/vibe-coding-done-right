import Foundation
import AppKit
import OSLog

extension CaptureSession {

    // MARK: - Recording Lifecycle

    /// Begins a new capture run: resets UI, reads the Cursor Context, pauses media,
    /// starts audio capture, arms the destination hotkeys. On any failure this
    /// rolls back to `.idle` or `.error` and fires an outcome.
    func startRecording() async {
        // Cancel any residual tasks from a previous run so they can't stomp on the new one.
        immediateActionTask?.cancel()
        immediateActionTask = nil
        pillResetTask?.cancel()
        pillResetTask = nil
        autoDismissTask?.cancel()
        autoDismissTask = nil
        preparationNarrationTask?.cancel()
        preparationNarrationTask = nil
        indicator.cancelPendingDismiss()
        indicator.hide()

        if case .error = state {
            transition(to: .idle)
        }

        guard case .idle = state else {
            Logger.app.warning("toggle pressed but not idle (phase: \(String(describing: self.status.phase)))")
            if case .transcribing = state {
                panel.buzz()
            }
            return
        }

        let run = CaptureRun(previousActiveApp: NSWorkspace.shared.frontmostApplication, audio: audio)
        transition(to: .preparing(run))

        // ADR-0006: the hotkey is never refused for an unready model. Audio
        // starts now and the model catches up in the background; if it hasn't
        // by stop, `processTranscription` holds the finished audio for it.
        showPanelMinimized()
        Logger.recording.info("Reading Cursor Context from app: \(run.previousActiveApp?.bundleIdentifier ?? "unknown")")

        // Audio starts first, so the Cursor Context read never delays the start
        // of recording. `processTranscription` waits for the read to finish.
        let started = await audio.startRecording(deviceUID: settings.audioSettings.preferredInputDeviceID)

        // ⇧⎋ during preparation ended this run while the audio started. The
        // recording this start began is its own to stop; a newer run's is not.
        guard isCurrent(run) else {
            if case .success(let handle) = started, let audioURL = audio.stop(handle) {
                try? FileManager.default.removeItem(at: audioURL)
            }
            Logger.app.info("Recording started after its run was discarded; stopped it")
            return
        }

        switch started {
        case .failure(let failure):
            transition(to: .error(failure.message))
            panel.setError(failure.message)
            scheduleAutoDismiss(after: Self.pillErrorDisplayDuration)
            emit(.failed, finalText: nil, destinationID: nil, historyConversationID: nil)
            Logger.app.error("Failed to start recording: \(String(describing: failure))")
            resetErrorAfterDelay()
            return
        case .success(let handle):
            run.own(handle)
        }

        transition(to: .recording(run))
        // The model this run needs may be one nothing has loaded — a Mode's
        // Transcription Override pins its own. Preparing it from here is what
        // makes the download run while the person speaks rather than after
        // they stop, and the narration below is what says so.
        prepareTranscription(effectiveTranscription.model)
        startPreparationNarration()
        recordingStartInstant = .now
        run.readCursorContext(with: cursorContextReader) { [panel] isAvailable in
            panel.setCursorContextAvailable(isAvailable)
        }

        // Pause media in the background now that audio is capturing. The
        // controller stores the in-flight task and resumeIfNeeded awaits it,
        // so a very short recording can't race pause and resume.
        if settings.audioSettings.pauseMediaDuringRecording {
            media.pauseIfNeeded()
        }

        // Notify delegate that recording started
        delegate?.captureSessionDidStartRecording(self)

        // A stop pressed in "Starting…" had no recording to stop until now.
        if run.pendingStop {
            stopRecordingAndTranscribe()
        }
    }

    /// Stops the active recording and kicks off transcription.
    func stopRecordingAndTranscribe() {
        guard case .recording(let run) = state else {
            Task { await media.resumeIfNeeded() }
            if !isTransientRecordingPhase() {
                indicator.hide()
            }
            return
        }

        recordingStartInstant = nil

        guard let audioURL = run.stopRecording() else {
            Task { await media.resumeIfNeeded() }
            transition(to: .error("No audio recorded"))
            panel.setError("No audio recorded")
            scheduleAutoDismiss(after: Self.pillErrorDisplayDuration)
            emit(.failed, finalText: nil, destinationID: nil, historyConversationID: nil)
            resetErrorAfterDelay()
            return
        }

        transition(to: .transcribing(run))
        panel.setPhase(.processing)

        // Notify delegate that recording stopped (before transcription begins)
        delegate?.captureSessionDidStopRecording(self)

        Logger.app.info("Recording stopped, transcribing...")

        Task { @MainActor in
            try? await Task.sleep(for: Self.audioSettleDelayBeforeResume)
            await self.media.resumeIfNeeded()
        }

        processingTask = Task { @MainActor in
            await self.processTranscription(audioURL: audioURL, run: run)
        }
    }

    /// Ends a run that is preparing to record (nothing was said yet, so this is
    /// a Discard that keeps nothing) or transcribing (a cancel). Safe to call
    /// from any phase.
    func cancelRecording() {
        let wasTranscribing = (status.phase == .transcribing)
        let wasPreparing = (status.phase == .preparingToRecord)

        guard wasTranscribing || wasPreparing else { return }

        let wasWaitingForModel = (preparationNarrationTask != nil)
        preparationNarrationTask?.cancel()
        preparationNarrationTask = nil

        transition(to: .idle)

        if wasTranscribing {
            processingTask?.cancel()
            processingTask = nil
        }

        Task { await media.resumeIfNeeded() }
        recordingStartInstant = nil
        overrides.clearAll()

        immediateActionTask?.cancel()
        immediateActionTask = nil
        panel.dismiss()
        // Cancelling while the model is still preparing throws away audio the
        // user has already spoken — the pill names that loss instead of showing
        // the cancel mark that ends an ordinary run.
        if wasPreparing {
            indicator.showDiscarded(savedToHistory: false)
        } else if wasWaitingForModel {
            indicator.showRecordingDiscarded()
        } else {
            indicator.showCancelled()
        }

        emit(wasPreparing ? .discarded : .cancelled, finalText: nil, destinationID: nil, historyConversationID: nil)
        Logger.app.info("\(wasTranscribing ? "Processing cancelled" : "Recording cancelled")")
    }

    // MARK: - Preview / Capture cancellation

    /// Tear down the capture UI without cancelling recording. Used when the panel
    /// loses focus or the user dismisses the preview. Saves preview history if present.
    func dismissOverlay(saveToHistory: Bool = true) {
        autoDismissTask?.cancel()
        autoDismissTask = nil
        immediateActionTask?.cancel()
        immediateActionTask = nil

        if saveToHistory, let handle = pendingPreview {
            textProcessor.recordDismissedPreview(handle)
        }

        pendingPreview = nil
        panel.dismiss()
        indicator.showDismissed()
        overrides.clearAll()
        if case .awaitingPreview = state {
            transition(to: .idle)
        }
        Logger.app.info("Capture dismissed")
    }

    /// Explicit cancel from the capture UI — removes the preview's conversation from history.
    func cancelCapture() {
        if let pending = pendingPreview {
            history.removeConversation(id: pending.input.conversationID)
            Logger.app.info("Capture cancelled and removed from history")
        }
        dismissOverlay(saveToHistory: false)
        indicator.showCancelled()

        // dismissOverlay only transitions to idle from .awaitingPreview.
        // When cancelling from .executing, we must explicitly go idle.
        if case .executing = state {
            transition(to: .idle)
        }

        if case .idle = status.phase {
            emit(.cancelled, finalText: nil, destinationID: nil, historyConversationID: nil)
        }
    }

    // MARK: - Helpers

    func scheduleAutoDismiss(after duration: Duration) {
        autoDismissTask?.cancel()
        autoDismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.cancelCapture()
        }
    }

    func resetErrorAfterDelay() {
        Task { [weak self] in
            try? await Task.sleep(for: Self.errorIndicatorDuration)
            guard let self else { return }
            if case .error = self.state {
                self.transition(to: .idle)
            }
        }
    }

    private func showPanelMinimized() {
        let config = PanelShowConfig(
            settings: settings,
            overrides: overrides,
            displayedTurn: nil,
            outputDestinations: settings.outputDestinations,
            initialAppName: run?.previousActiveApp?.localizedName,
            audioRecorder: audio,
            minimized: true
        )
        panel.show(config: config)
        panel.setPhase(.recording)
        panel.minimize()
    }

    /// Keeps the pill honest about a model that is not ready: which phase it is
    /// in, how long it has been there, and that the audio is not lost. It runs
    /// from recording start rather than from the stop, because a user told only
    /// after speaking learns the cost of a download too late to decide against
    /// it. It ends the moment the model is ready, or the run does.
    private func startPreparationNarration() {
        preparationNarrationTask?.cancel()
        preparationNarrationTask = Task { @MainActor [weak self] in
            var notice = ModelPreparationNotice()
            var announced = false
            while !Task.isCancelled {
                guard let self, self.runAwaitsTranscript else { break }
                guard let line = notice.line(for: await self.transcription.initPhase) else { break }
                self.panel.setPreparationNotice(line)
                announced = true
                try? await Task.sleep(for: Self.preparationNoticeInterval)
            }
            // A cancelled task is a superseded one: whoever cancelled it owns
            // the panel now, so it must not clear their line or drop their task.
            guard !Task.isCancelled, let self else { return }
            if announced {
                self.panel.setPreparationNotice(nil)
            }
            self.preparationNarrationTask = nil
        }
    }

    /// The window in which the model still matters to this run: audio is being
    /// captured, or has been captured and is waiting to be transcribed.
    private var runAwaitsTranscript: Bool {
        switch status.phase {
        case .preparingToRecord, .recording, .transcribing: true
        default: false
        }
    }

    private func isTransientRecordingPhase() -> Bool {
        switch status.phase {
        case .preparingToRecord, .transcribing: true
        default: false
        }
    }
}
