import Foundation
import AppKit
import OSLog

extension CaptureSession {

    // MARK: - Transcription

    /// Transcribes the recorded audio, runs the pipeline via TextProcessor,
    /// and maps the resulting disposition to UI transitions. Cancellation-aware at every await.
    func processTranscription(of recording: Task<URL?, Never>, run: CaptureRun) async {
        guard let audioURL = await recording.value else {
            guard isCurrent(run) else { return }
            processingTask = nil
            endRun(withError: Self.noAudioMessage)
            return
        }
        // The audio goes to the Recording Store once it has a transcript, so
        // it can sit beside the History entry that transcript becomes.
        var hasTranscript = false
        defer {
            if hasTranscript, recordingStore.isEnabled {
                Task { [recordingStore, conversationID = run.conversationID] in
                    await recordingStore.take(audioURL, for: conversationID)
                }
            } else {
                try? FileManager.default.removeItem(at: audioURL)
            }
        }
        do {
            // Resolved once, before the wait: the Mode may have been switched
            // while the run was in flight, and the model waited for, the
            // settings sent and the call made must all be about the same one.
            let effective = effectiveTranscription
            let provider = resolveTranscription(effective.model)
            // Idempotent, and normally a no-op — recording start asked for this
            // model already. It matters when the Mode changed since: a model
            // nobody began preparing would be waited for forever.
            prepareTranscription(effective.model)

            // The run may have started before the model was ready — ADR-0006:
            // the hotkey never refuses. This is the one moment the app cannot
            // proceed without the model, so the wait lives here. The pill has
            // been narrating the phase since the recording began.
            try await provider.waitUntilReady(pollingEvery: Self.modelReadinessPollingInterval)
            guard isCurrent(run) else { return }

            // A run discarded just before this one may still be decoding.
            let rawText = try await decodeTurnstile.takingTurn {
                try Task.checkCancellation()
                let transcriptionStart = ContinuousClock.now
                let text = try await provider.transcribe(
                    audioFileURL: audioURL,
                    settings: effective.settings,
                    spellingHints: SpellingHints(substitutionStore.substitutions)
                )
                Logger.app.info("Transcribed in \(transcriptionStart.duration(to: .now)): \(text)")
                return text
            }
            guard isCurrent(run) else { return }
            hasTranscript = !rawText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

            let cursorContext = await run.cursorContext
            guard isCurrent(run) else { return }

            // Consume a destination override smuggled in by the destination hotkey.
            if let override = run.destinationOverrideID {
                run.hadDestinationOverride = true
                overrides.destinationOverride = override
            }

            let mode = settings.activeMode
            let input = makeTranscriptionInput(text: rawText, run: run, cursorContext: cursorContext, mode: mode)

            // Populate the panel with raw text so the user can see it if they expand.
            panel.populateImmediateActionText(segments: input.inputSegments)

            processingTask = nil
            transition(to: .executing(run))

            await runWithTextProcessor(input: input, run: run)
        } catch {
            // An ended run must not clear a newer run's `processingTask`.
            guard isCurrent(run) else {
                Logger.app.info("Processing of an ended run stopped: \(error)")
                return
            }
            processingTask = nil
            Logger.app.error("Pipeline failed: \(error)")
            endRun(withError: error is CancellationError ? Self.interruptedTranscriptionMessage : error.localizedDescription)
        }
    }

    // MARK: - TextProcessor Integration

    /// Routes through TextProcessor and maps dispositions to UI transitions.
    private func runWithTextProcessor(input: TranscriptionInput, run: CaptureRun) async {
        immediateActionTask = Task { @MainActor in
            let disposition: ProcessingDisposition
            do {
                disposition = try await self.textProcessor.process(input)
            } catch {
                guard !Task.isCancelled, self.isCurrent(run) else { return }
                self.panel.setError(error.localizedDescription)
                self.indicator.hide()
                self.immediateActionTask = nil
                self.transition(to: .idle)
                self.emit(.failed, finalText: nil, destinationID: nil, historyConversationID: nil)
                Logger.app.error("Pipeline processing failed: \(error)")
                return
            }

            guard !Task.isCancelled, self.isCurrent(run) else { return }

            switch disposition {
            case .empty:
                self.panel.setError("No speech detected")
                self.scheduleAutoDismiss(after: Self.pillErrorDisplayDuration)
                self.processingTask = nil
                self.transition(to: .idle)
                self.emit(.failed, finalText: nil, destinationID: nil, historyConversationID: nil)

            case .preview(let handle):
                self.panel.showPreview(text: handle.displayText, modeName: handle.modeName)
                if let err = handle.aiErrorMessage {
                    self.panel.setAIProcessingError(err)
                }
                self.pendingPreview = handle
                self.immediateActionTask = nil
                self.indicator.hide()
                self.transition(to: .awaitingPreview(run))
                let outcomeKind: Outcome.Kind = handle.aiErrorMessage != nil ? .aiProcessingFallback : .previewShown
                self.emit(
                    outcomeKind,
                    finalText: handle.displayText,
                    destinationID: input.destination.id,
                    historyConversationID: input.conversationID
                )
                if handle.aiErrorMessage != nil {
                    Logger.app.warning("AI processing failed, showing preview with fallback text for retry")
                } else {
                    Logger.app.info("Preview shown, awaiting confirmation")
                }

            case .execute(let result):
                self.immediateActionTask = nil
                self.panel.dismiss()
                self.transition(to: .idle)
                self.indicator.showSuccess(destinationName: result.destinationName)
                self.emit(
                    .executed,
                    finalText: result.text,
                    destinationID: input.destination.id,
                    historyConversationID: input.conversationID
                )
                Logger.app.info("Capture pipeline complete")
            }
        }
    }

    // MARK: - Preview Confirmation

    func confirmPreview() {
        guard let handle = pendingPreview, let run else { return }
        pendingPreview = nil
        panel.orderOut()
        transition(to: .executing(run))

        immediateActionTask = Task { @MainActor in
            do {
                try await self.textProcessor.confirm(handle)
            } catch {
                guard !Task.isCancelled, self.isCurrent(run) else { return }
                self.panel.setError(error.localizedDescription)
                // Record partial history so the user keeps the transcription even if output failed.
                self.textProcessor.recordDismissedPreview(handle)
                self.indicator.hide()
                self.immediateActionTask = nil
                self.transition(to: .idle)
                self.emit(.failed, finalText: handle.displayText, destinationID: handle.input.destination.id, historyConversationID: handle.input.conversationID)
                Logger.app.error("Pipeline action failed: \(error)")
                return
            }

            guard !Task.isCancelled, self.isCurrent(run) else { return }
            self.immediateActionTask = nil
            self.panel.dismiss()
            self.transition(to: .idle)
            self.indicator.showSuccess(destinationName: handle.input.destination.name.lowercased())
            self.emit(
                .executed,
                finalText: handle.displayText,
                destinationID: handle.input.destination.id,
                historyConversationID: handle.input.conversationID
            )
            Logger.app.info("Capture pipeline complete")
        }
    }

    func confirmPreviewWithDestination(_ destinationID: UUID) {
        guard let handle = pendingPreview, let run else { return }
        pendingPreview = nil
        panel.orderOut()
        transition(to: .executing(run))

        let destination = settings.outputDestination(for: destinationID)

        immediateActionTask = Task { @MainActor in
            do {
                try await self.textProcessor.confirm(handle, destinationOverride: destinationID)
            } catch {
                guard !Task.isCancelled, self.isCurrent(run) else { return }
                self.panel.setError(error.localizedDescription)
                self.textProcessor.recordDismissedPreview(handle)
                self.indicator.hide()
                self.immediateActionTask = nil
                self.transition(to: .idle)
                self.emit(.failed, finalText: handle.displayText, destinationID: destinationID, historyConversationID: handle.input.conversationID)
                Logger.app.error("Pipeline action failed: \(error)")
                return
            }

            guard !Task.isCancelled, self.isCurrent(run) else { return }
            self.immediateActionTask = nil
            self.panel.dismiss()
            self.transition(to: .idle)
            self.indicator.showSuccess(destinationName: destination.name.lowercased())
            self.emit(
                .executed,
                finalText: handle.displayText,
                destinationID: destinationID,
                historyConversationID: handle.input.conversationID
            )
            Logger.app.info("Capture pipeline complete")
        }
    }

    // MARK: - AI Retry

    func retryAIProcessing() {
        guard let handle = pendingPreview, let run else { return }

        panel.setPhase(.processing)

        immediateActionTask = Task { @MainActor in
            do {
                let disposition = try await self.textProcessor.retryAI(handle)
                guard !Task.isCancelled, self.isCurrent(run) else { return }

                switch disposition {
                case .preview(let newHandle):
                    if let err = newHandle.aiErrorMessage {
                        self.panel.setAIProcessingError(err)
                    } else {
                        self.panel.showPreview(text: newHandle.displayText, modeName: newHandle.modeName)
                    }
                    self.pendingPreview = newHandle
                    self.immediateActionTask = nil
                    self.emit(
                        newHandle.aiErrorMessage != nil ? .aiProcessingFallback : .previewShown,
                        finalText: newHandle.displayText,
                        destinationID: handle.input.destination.id,
                        historyConversationID: handle.input.conversationID
                    )
                    if newHandle.aiErrorMessage != nil {
                        Logger.app.warning("AI processing retry failed: \(newHandle.aiErrorMessage!)")
                    } else {
                        Logger.app.info("AI processing retry succeeded")
                    }

                case .execute, .empty:
                    break // Retry always returns preview
                }
            } catch {
                guard !Task.isCancelled, self.isCurrent(run) else { return }
                self.panel.setAIProcessingError(error.localizedDescription)
                self.immediateActionTask = nil
                Logger.app.warning("AI processing retry failed: \(error)")
            }
        }
    }

    // MARK: - Preview rules

    /// The rule: destination override during recording skips preview even when
    /// `mode.showPreview` is true. Named because the test name is the rule.
    nonisolated static func shouldShowPreview(mode: Mode, hadDestinationOverride: Bool) -> Bool {
        mode.showPreview && !hadDestinationOverride
    }

    // MARK: - History (for dismiss path)

    func finalizeHistoryForDismiss() {
        guard let handle = pendingPreview else { return }
        textProcessor.recordDismissedPreview(handle)
    }

    // MARK: - Input Construction

    func makeTranscriptionInput(
        text: String,
        run: CaptureRun,
        cursorContext: CursorContext?,
        mode: Mode
    ) -> TranscriptionInput {
        let destinationID = overrides.resolvedDestinationID(for: mode)
        let destination = settings.outputDestination(for: destinationID)
        let effectiveStyle = styleProvider()
        return TranscriptionInput(
            text: text,
            mode: mode,
            conversationID: run.conversationID,
            destination: destination,
            targetAppPID: run.previousActiveApp?.processIdentifier,
            cursorContext: cursorContext,
            parameterValues: overrides.resolvedParameterValues(for: mode),
            variableEnvironment: settings.variableEnvironment,
            aiAPIKey: settings.storedAPIKey(for: mode.aiProvider),
            inputSegments: [InputSegment(text: text)],
            hadDestinationOverride: run.hadDestinationOverride,
            removeFillerWords: settings.removeFillerWords,
            style: effectiveStyle,
            saveResultToClipboard: mode.saveResultToClipboard,
            substitutions: substitutionStore.substitutions
        )
    }
}
