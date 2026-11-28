import Foundation
import AppKit
import OSLog

/// Pauses the media that plays while a recording runs, and plays it again
/// when the last recording that holds the pause ends. A resume only ends the
/// pause it was given; a newer recording's pause stays in place.
@MainActor
final class MediaPlaybackController {
    /// How long a pause or resume AppleScript may run before it is ended. A
    /// media app that does not answer must not hold the pause or resume.
    private static let appleScriptTimeLimit: Duration = .seconds(5)

    private let mediaRemoteClient: any NowPlayingControlling
    private let appleScript: AppleScriptRunner

    convenience init() {
        self.init(nowPlaying: MediaRemoteClient())
    }

    init(nowPlaying: any NowPlayingControlling) {
        self.mediaRemoteClient = nowPlaying
        self.appleScript = AppleScriptRunner(timeLimit: Self.appleScriptTimeLimit)
    }

    // MARK: - Backend Selection

    private enum Backend {
        case mediaRemote
        case appleScript
    }

    /// Resolved lazily on the first pause via the adapter's `test` command.
    private var backend: Backend?

    // MARK: - State

    /// What one pause stopped, so that its resume plays exactly that again.
    private enum PausedMedia {
        case nothing
        case nowPlaying
        case apps(Set<MediaApp>)
    }

    /// The pause in place: its work, which can still be running, and how many
    /// `MediaPause` holds are not let go of yet.
    private struct Pause {
        let work: Task<PausedMedia, Never>
        var holders: Int
    }

    /// Nil when no recording holds media paused.
    private var pause: Pause?
    /// The resume that ended the last pause. A new pause waits for it, so it
    /// sees what really plays instead of media that is about to play again.
    private var lastResume: Task<Void, Never>?

    // MARK: - Pause / Resume

    /// Pauses in the background and returns at once, so recording start is not
    /// held by backend resolution or IPC. While media is paused already, the
    /// caller joins that pause. The caller hands the returned hold back to
    /// `resume(_:)` when it is done with the pause.
    func pauseIfNeeded() -> MediaPause {
        if var pause {
            pause.holders += 1
            self.pause = pause
            return MediaPause()
        }
        let previousResume = lastResume
        let work = Task { [weak self] () -> PausedMedia in
            await previousResume?.value
            guard let self else { return .nothing }
            return await self.pauseWhatIsPlaying()
        }
        pause = Pause(work: work, holders: 1)
        return MediaPause()
    }

    /// Pre-warms backend resolution at app launch so the first pause call
    /// doesn't pay the ~50-500ms MediaRemote probe on the hot path.
    func prewarmBackend() async {
        _ = await resolveBackend()
    }

    /// Lets go of `hold`. The last hold waits for the pause to finish, then
    /// plays what it stopped. A hold already let go of does nothing, so a late
    /// second resume cannot end a pause that a newer recording holds.
    func resume(_ hold: MediaPause) async {
        guard hold.isHeld, var pause else { return }
        hold.isHeld = false
        pause.holders -= 1
        guard pause.holders == 0 else {
            self.pause = pause
            return
        }
        self.pause = nil
        let work = pause.work
        let resume = Task { [weak self] in
            let paused = await work.value
            await self?.resume(paused)
        }
        lastResume = resume
        await resume.value
    }

    private func pauseWhatIsPlaying() async -> PausedMedia {
        let start = ContinuousClock.now
        let backend = await resolveBackend()
        Logger.audio.info("pauseIfNeeded: resolveBackend done (+\(start.duration(to: .now)))")

        let paused: PausedMedia
        switch backend {
        case .mediaRemote:
            paused = await pauseViaMediaRemote()
        case .appleScript:
            paused = await pauseViaAppleScript()
        }
        Logger.audio.info("pauseIfNeeded: complete (+\(start.duration(to: .now)))")
        return paused
    }

    private func resume(_ paused: PausedMedia) async {
        switch paused {
        case .nothing:
            return
        case .nowPlaying:
            await mediaRemoteClient.play()
            Logger.audio.info("MediaRemote: resumed playback")
        case .apps(let apps):
            await resumeViaAppleScript(apps)
        }
    }

    // MARK: - Backend Resolution

    private func resolveBackend() async -> Backend {
        if let backend {
            Logger.audio.info("resolveBackend: cached (\(String(describing: backend)))")
            return backend
        }

        let testStart = ContinuousClock.now
        let available = await mediaRemoteClient.test()
        Logger.audio.info("resolveBackend: test() done (+\(testStart.duration(to: .now))), available=\(available)")
        let resolved: Backend = available ? .mediaRemote : .appleScript
        backend = resolved

        Logger.audio.info("Media playback backend: \(available ? "MediaRemote" : "AppleScript")")
        return resolved
    }

    // MARK: - MediaRemote Backend

    private func pauseViaMediaRemote() async -> PausedMedia {
        let getNowPlayingStart = ContinuousClock.now
        guard let nowPlaying = await mediaRemoteClient.getNowPlaying(),
              nowPlaying.isPlaying else {
            Logger.audio.info("MediaRemote: nothing playing, skipping pause (+\(getNowPlayingStart.duration(to: .now)) for getNowPlaying)")
            return .nothing
        }

        await mediaRemoteClient.pause()
        Logger.audio.info("MediaRemote: paused (\(nowPlaying.title ?? "unknown"))")
        return .nowPlaying
    }

    // MARK: - AppleScript Backend (fallback)

    private enum MediaApp: String, CaseIterable, Hashable {
        case music = "Music"
        case spotify = "Spotify"

        /// AppleScript that checks if the app is running and currently playing,
        /// and pauses it if so. Returns "paused" when it actually paused the app,
        /// "skipped" otherwise. The `application is running` guard prevents macOS
        /// from launching the app just to send it a command.
        var pauseScript: String {
            """
            if application "\(rawValue)" is running then
                tell application "\(rawValue)"
                    if player state is playing then
                        pause
                        return "paused"
                    end if
                end tell
            end if
            return "skipped"
            """
        }

        /// AppleScript that resumes playback if the app is still running.
        var resumeScript: String {
            """
            if application "\(rawValue)" is running then
                tell application "\(rawValue)"
                    play
                end tell
            end if
            """
        }
    }

    private func pauseViaAppleScript() async -> PausedMedia {
        var pausedApps: Set<MediaApp> = []
        await withTaskGroup(of: MediaApp?.self) { group in
            for app in MediaApp.allCases {
                group.addTask {
                    let result = await self.appleScript.run(app.pauseScript)
                    return result == "paused" ? app : nil
                }
            }

            for await app in group {
                if let app {
                    pausedApps.insert(app)
                }
            }
        }

        if pausedApps.isEmpty {
            Logger.audio.info("AppleScript: no media apps were playing, nothing paused")
            return .nothing
        }
        let names = pausedApps.map(\.rawValue).sorted().joined(separator: ", ")
        Logger.audio.info("AppleScript: paused \(names)")
        return .apps(pausedApps)
    }

    private func resumeViaAppleScript(_ apps: Set<MediaApp>) async {
        await withTaskGroup(of: Void.self) { group in
            for app in apps {
                group.addTask {
                    _ = await self.appleScript.run(app.resumeScript)
                }
            }
        }

        let names = apps.map(\.rawValue).sorted().joined(separator: ", ")
        Logger.audio.info("AppleScript: resumed \(names)")
    }
}

/// One recording's hold on the media pause, from `pauseIfNeeded()`. Only the
/// first `resume(_:)` of a hold counts.
@MainActor
final class MediaPause {
    fileprivate var isHeld = true
}
