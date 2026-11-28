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
    private(set) var cursorContext: CursorContext?
    /// Set by a destination hotkey while recording, read when the transcript
    /// is ready.
    var destinationOverrideID: UUID?
    var hadDestinationOverride = false
    /// A stop pressed in "Starting…", applied once the recording has started.
    var pendingStop = false
    /// The Cursor Context read, which finishes after recording starts.
    private(set) var cursorContextRead: Task<Void, Never>?

    private let audio: any AudioRecording
    private var recording: RecordingHandle?
    private var appSwitchObserver: NSObjectProtocol?
    private var hasEnded = false

    init(previousActiveApp: NSRunningApplication?, audio: any AudioRecording) {
        self.previousActiveApp = previousActiveApp
        self.audio = audio
    }

    /// Takes charge of the recording a start began for this run.
    func own(_ recording: RecordingHandle) {
        self.recording = recording
    }

    /// Stops this run's recording and hands over its file. Nil when this run
    /// records nothing.
    func stopRecording() -> URL? {
        guard let recording else { return nil }
        self.recording = nil
        return audio.stop(recording)
    }

    /// Stops what the run started: the app-switch watch, the Cursor Context
    /// read, and a recording nobody took. Safe to call more than once.
    func end() {
        hasEnded = true
        cursorContextRead?.cancel()
        if let appSwitchObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver)
            self.appSwitchObserver = nil
        }
        if let audioURL = stopRecording() {
            try? FileManager.default.removeItem(at: audioURL)
        }
    }

    // MARK: - Cursor Context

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
        }
    }

    private func didRead(
        _ cursorContext: CursorContext?,
        from bundleID: String?,
        report: @escaping @MainActor @Sendable (Bool) -> Void
    ) {
        guard !hasEnded else { return }
        self.cursorContext = cursorContext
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
