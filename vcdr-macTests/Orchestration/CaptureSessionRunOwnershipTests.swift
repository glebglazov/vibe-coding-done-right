import AppKit
import Testing
@testable import vcdr_mac

/// A step that finishes late must not act on a Capture Session run that is no
/// longer the current one: a cancelled run's decode, Cursor Context read or
/// microphone start, and the app-switch watch of a run that has ended.
@Suite("CaptureSession — Run Ownership")
struct CaptureSessionRunOwnershipTests {

    private static let settleDuration: Duration = .milliseconds(200)
    private static let pollingInterval: Duration = .milliseconds(10)
    private static let waitTimeout: Duration = .seconds(5)
    private static let finishedRunsBeforeTheCurrentOne = 3

    enum StartOrder: CaseIterable {
        case cancelledRunFirst
        case newRunFirst
    }

    @Test("A cancelled run's decode that fails late leaves the new recording running")
    @MainActor
    func lateDecodeFailureLeavesTheNewRecordingRunning() async throws {
        let env = CaptureSessionTestEnvironment(
            mockProvider: MockTranscriptionProvider(holdsTranscriptionsOpen: true)
        )
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.session.toggle()
        #expect(await waitUntil { env.mockProvider.transcribeCallCount == 1 })
        env.session.cancel()
        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })

        env.mockProvider.releaseTranscriptions(throwing: TranscriptionError.transcriptionFailed("cancelled"))
        try await Task.sleep(for: Self.settleDuration)

        #expect(env.session.status.phase == .recording)
        #expect(!env.fakePanel.calls.contains { if case .setError = $0 { true } else { false } })
        env.session.cancel()
    }

    @Test("A cancel while the Cursor Context read is still running delivers nothing")
    @MainActor
    func cancelDuringCursorContextReadDeliversNothing() async throws {
        let reader = HeldCursorContextReader()
        let env = CaptureSessionTestEnvironment(cursorContextReader: reader)
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.session.toggle()
        #expect(await waitUntil { env.mockProvider.transcribeCallCount == 1 })
        try await Task.sleep(for: Self.settleDuration)
        #expect(env.session.status.phase == .transcribing)

        env.session.cancel()
        await reader.release()
        try await Task.sleep(for: Self.settleDuration)

        #expect(env.session.status.phase == .idle)
        #expect(await env.session.waitForNextIdle(timeout: .seconds(1))?.kind == .cancelled)
        #expect(env.history.conversations.isEmpty)
        #expect(!env.fakePanel.calls.contains { if case .populateImmediateActionText = $0 { true } else { false } })
    }

    @Test(
        "A microphone start that finishes after its run was cancelled stops its own recording",
        arguments: StartOrder.allCases
    )
    @MainActor
    func lateStartOfACancelledRunStopsItsOwnRecording(order: StartOrder) async throws {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }
        env.audioRecorder.holdsStartsOpen = true

        env.session.toggle()
        #expect(await waitUntil { env.audioRecorder.heldStartCount == 1 })
        env.session.cancel()
        env.session.toggle()
        #expect(await waitUntil { env.audioRecorder.heldStartCount == 2 })

        let releaseOrder = order == .cancelledRunFirst ? [0, 1] : [1, 0]
        for index in releaseOrder {
            env.audioRecorder.releaseStart(index)
            try await Task.sleep(for: Self.settleDuration)
        }

        #expect(env.session.status.phase == .recording)
        let newRunFile = try #require(env.audioRecorder.startedFiles.last)
        #expect(env.audioRecorder.liveFiles == [newRunFile])

        env.session.toggle()
        #expect(await env.session.waitForNextIdle()?.kind == .executed)
        #expect(env.mockProvider.receivedAudioFileURL == newRunFile)
        #expect(env.audioRecorder.liveFiles.isEmpty)
    }

    @Test(
        "The waveform shows the current run's recording after a cancelled run's late start is stopped",
        arguments: StartOrder.allCases
    )
    @MainActor
    func waveformFollowsTheCurrentRun(order: StartOrder) async throws {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }
        env.audioRecorder.holdsStartsOpen = true

        env.session.toggle()
        #expect(await waitUntil { env.audioRecorder.heldStartCount == 1 })
        env.session.cancel()
        env.session.toggle()
        #expect(await waitUntil { env.audioRecorder.heldStartCount == 2 })

        let releaseOrder = order == .cancelledRunFirst ? [0, 1] : [1, 0]
        for index in releaseOrder {
            env.audioRecorder.releaseStart(index)
            try await Task.sleep(for: Self.settleDuration)
        }

        let newRunFile = try #require(env.audioRecorder.startedFiles.last)
        #expect(env.audioRecorder.meteredFile == newRunFile)
        env.session.cancel()
    }

    @Test("A stop pressed while the recording starts stops it once it has started")
    @MainActor
    func stopPressedWhileStartingIsApplied() async {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }
        env.audioRecorder.holdsStartsOpen = true

        env.session.toggle()
        #expect(await waitUntil { env.audioRecorder.heldStartCount == 1 })
        #expect(env.session.status.phase == .preparingToRecord)
        env.session.toggle()
        env.audioRecorder.releaseStart(0)

        #expect(await env.session.waitForNextIdle(timeout: .seconds(2))?.kind == .executed)
        #expect(!env.fakePanel.calls.contains(.buzz))
        #expect(env.audioRecorder.liveFiles.isEmpty)
        env.session.cancel()
    }

    @Test("Only the current run reacts when the person switches apps")
    @MainActor
    func onlyTheCurrentRunWatchesAppSwitches() async throws {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }
        let frontmost = try #require(NSWorkspace.shared.frontmostApplication?.bundleIdentifier)
        let otherApp = try #require(NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier != nil && $0.bundleIdentifier != frontmost
        })

        for _ in 0..<Self.finishedRunsBeforeTheCurrentOne {
            env.session.toggle()
            #expect(await env.waitForPhase { $0 == .recording })
            env.session.toggle()
            #expect(await env.session.waitForNextIdle()?.kind == .executed)
        }
        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        let runCount = Self.finishedRunsBeforeTheCurrentOne + 1
        #expect(await waitUntil { cursorContextReports(env.fakePanel).count == runCount })
        let staleBefore = cursorContextReports(env.fakePanel).filter { !$0 }.count

        NSWorkspace.shared.notificationCenter.post(
            name: NSWorkspace.didActivateApplicationNotification,
            object: NSWorkspace.shared,
            userInfo: [NSWorkspace.applicationUserInfoKey: otherApp]
        )
        try await Task.sleep(for: Self.settleDuration)

        let staleAfter = cursorContextReports(env.fakePanel).filter { !$0 }.count
        #expect(staleAfter - staleBefore == 1)
        env.session.cancel()
    }

    @Test("A Discard after a switch to a Mode whose model is not prepared asks for that model")
    @MainActor
    func discardPreparesTheModelOfTheModeItUses() async throws {
        let env = CaptureSessionTestEnvironment(
            alternateProvider: MockTranscriptionProvider(
                model: .whisperLargeV3Turbo,
                isReady: false,
                preparationPhase: .downloadingModel,
                result: "discarded words"
            )
        )
        defer { env.cleanup() }

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.overrideActiveMode(with: .whisperLargeV3Turbo)
        env.session.cancel()

        #expect(env.preparedModels.models.contains(.whisperLargeV3Turbo))
        env.alternateProvider.becomeReady()
        await env.discardedCaptures.awaitFinalizations()
        #expect(env.history.conversations.contains { $0.inputText == "discarded words" && $0.status.isDiscarded })
    }

    @Test("A slow stop shows Transcribing at once, and a cancel during it transcribes nothing and deletes the file")
    @MainActor
    func cancelDuringSlowStopTranscribesNothing() async throws {
        let env = CaptureSessionTestEnvironment()
        defer { env.cleanup() }
        env.audioRecorder.holdsStopsOpen = true

        env.session.toggle()
        #expect(await env.waitForPhase { $0 == .recording })
        env.session.toggle()
        #expect(await waitUntil { env.audioRecorder.heldStopCount == 1 })
        #expect(env.session.status.phase == .transcribing)

        env.session.cancel()
        #expect(env.session.status.phase == .idle)
        env.audioRecorder.releaseStops()
        let file = try #require(env.audioRecorder.startedFiles.first)
        #expect(await waitUntil { !FileManager.default.fileExists(atPath: file.path) })
        #expect(env.mockProvider.transcribeCallCount == 0)
        #expect(env.session.status.phase == .idle)
    }

    // MARK: - Helpers

    @MainActor
    private func waitUntil(_ condition: @MainActor () -> Bool) async -> Bool {
        let start = ContinuousClock.now
        while start.duration(to: .now) < Self.waitTimeout {
            if condition() { return true }
            try? await Task.sleep(for: Self.pollingInterval)
        }
        return false
    }

    /// Every Cursor Context availability the panel was told, in order.
    @MainActor
    private func cursorContextReports(_ panel: FakeCapturePanel) -> [Bool] {
        panel.calls.compactMap {
            guard case .setCursorContextAvailable(let available) = $0 else { return nil }
            return available
        }
    }
}
