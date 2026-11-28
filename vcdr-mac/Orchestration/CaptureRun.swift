import AppKit
import OSLog

/// One run of a Capture Session, from the hotkey to the delivered text: what
/// the run knows, and what it started. `end()` stops all of it, so nothing a
/// run started can act on the run after it.
@MainActor
final class CaptureRun {
    let conversationID = UUID()
    /// The Initial App.
    let previousActiveApp: NSRunningApplication?
    /// Set by a destination hotkey while recording, read when the transcript
    /// is ready.
    var destinationOverrideID: UUID?
    var hadDestinationOverride = false
    /// A stop pressed in "Starting…", applied once the recording has started.
    var pendingStop = false
    /// The Cursor Context read, which finishes after recording starts.
    private var cursorContextRead: Task<CursorContext?, Never>?

    private let audio: any AudioRecording
    private let media: MediaPlaybackController
    private var recording: RecordingHandle?
    private var mediaPause: MediaPause?
    private var appSwitchObserver: NSObjectProtocol?
    private var hasEnded = false

    init(
        previousActiveApp: NSRunningApplication?,
        audio: any AudioRecording,
        media: MediaPlaybackController
    ) {
        self.previousActiveApp = previousActiveApp
        self.audio = audio
        self.media = media
    }

    /// Takes charge of the recording a start began for this run. A run that
    /// has already ended throws it away.
    func own(_ recording: RecordingHandle) {
        guard !hasEnded else {
            Logger.app.info("Recording started after its run ended; throwing it away")
            throwAway(recording)
            return
        }
        self.recording = recording
        audio.showLevels(of: recording)
    }

    func records(_ recording: RecordingHandle) -> Bool {
        self.recording == recording
    }

    /// Takes charge of the media pause this run holds while it records.
    func own(_ mediaPause: MediaPause) {
        self.mediaPause = mediaPause
    }

    /// Lets go of this run's media pause after `delay`. Only the first call
    /// acts, so a stop and a later cancel of one run resume once.
    func resumeMedia(after delay: Duration = .zero) {
        guard let mediaPause else { return }
        self.mediaPause = nil
        Task { [media] in
            try? await Task.sleep(for: delay)
            await media.resume(mediaPause)
        }
    }

    /// Starts to stop this run's recording. The task hands over the file once
    /// it is complete. Nil when this run records nothing.
    func stopRecording() -> Task<URL?, Never>? {
        guard let recording else { return nil }
        self.recording = nil
        return Task { [audio] in await audio.stop(recording) }
    }

    /// Stops what the run started: the app-switch watch, the Cursor Context
    /// read, a recording nobody took, and a media pause still held. Safe to
    /// call more than once.
    func end() {
        hasEnded = true
        resumeMedia()
        cursorContextRead?.cancel()
        if let appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver)
            self.appSwitchObserver = nil
        }
        if let recording {
            self.recording = nil
            throwAway(recording)
        }
    }

    /// Stops a recording nobody will read, and deletes its file.
    private func throwAway(_ recording: RecordingHandle) {
        Task { [audio] in
            if let audioURL = await audio.stop(recording) {
                try? FileManager.default.removeItem(at: audioURL)
            }
        }
    }

    // MARK: - Cursor Context

    /// What the Cursor Context read found, once it has finished. Nil when it
    /// found nothing or never ran.
    var cursorContext: CursorContext? {
        get async { await cursorContextRead?.value ?? nil }
    }

    /// Reads the Cursor Context of the Initial App, then watches for a switch
    /// to another app, which makes it stale. `report` hears whether a usable
    /// Cursor Context is there, while the run lasts.
    func readCursorContext(
        with reader: any CursorContextReading,
        report: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        let bundleID = previousActiveApp?.bundleIdentifier
        let pid = previousActiveApp?.processIdentifier
        // Detached so the AX round-trips run off MainActor — otherwise they
        // queue ahead of UI updates that happen during recording.
        cursorContextRead = Task.detached { [weak self] in
            let cursorContext = await reader.read(bundleIdentifier: bundleID, pid: pid)
            await self?.didRead(cursorContext, from: bundleID, report: report)
            return cursorContext
        }
    }

    private func didRead(
        _ cursorContext: CursorContext?,
        from bundleID: String?,
        report: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        guard !hasEnded else { return }
        report(cursorContext != nil)
        Logger.recording.info("Cursor context capture: \(cursorContext != nil ? "available" : "unavailable")")
        guard let bundleID else { return }
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let activated = app?.bundleIdentifier, activated != bundleID else { return }
            Logger.recording.info("User switched apps during recording - cursor context is now stale")
            MainActor.assumeIsolated { report(false) }
        }
    }
}
