import Foundation
import OSLog

/// Wraps the mediaremote-adapter Perl script for reading now-playing state
/// and sending explicit pause/play commands via Apple's private MediaRemote
/// framework. The adapter routes calls through `/usr/bin/perl` which carries
/// a `com.apple.perl5` entitlement, granting access on macOS 15.4+.
final class MediaRemoteClient: Sendable {

    // MARK: - Constants

    private static let perlPath = "/usr/bin/perl"
    private static let scriptName = "mediaremote-adapter"
    private static let scriptExtension = "pl"
    private static let libraryName = "MediaRemoteAdapter"
    private static let libraryExtension = "dylib"
    private static let resourceSubdirectory = "MediaRemote"
    private static let commandTest = "test"
    private static let commandGet = "get"
    private static let commandSend = "send"
    /// MRMediaRemoteSendCommand kMRPause
    private static let sendArgPause = "1"
    /// MRMediaRemoteSendCommand kMRPlay
    private static let sendArgPlay = "0"
    /// How long one adapter command may run before it is ended, so a stuck
    /// MediaRemote call cannot hold a pause or resume.
    private static let adapterTimeLimit: Duration = .seconds(5)

    // MARK: - Now Playing Info

    struct NowPlayingInfo: Sendable {
        let isPlaying: Bool
        let title: String?
        let bundleIdentifier: String?
    }

    // MARK: - Public API

    /// Tests whether the MediaRemote adapter is functional on this system.
    /// Returns `true` if the adapter responds correctly, `false` otherwise.
    func test() async -> Bool {
        guard let (scriptPath, libraryPath) = resolvePaths() else {
            Logger.audio.warning("MediaRemote adapter resources not found in app bundle")
            return false
        }

        let result = await runAdapter(
            scriptPath: scriptPath,
            libraryPath: libraryPath,
            command: Self.commandTest
        )
        let success = result?.exitCode == 0
        Logger.audio.info("MediaRemote adapter test: \(success ? "passed" : "failed")")
        return success
    }

    /// Gets the current now-playing info. Returns `nil` if nothing is playing
    /// or if the adapter is unavailable.
    func getNowPlaying() async -> NowPlayingInfo? {
        guard let (scriptPath, libraryPath) = resolvePaths() else { return nil }

        guard let result = await runAdapter(
            scriptPath: scriptPath,
            libraryPath: libraryPath,
            command: Self.commandGet
        ), result.exitCode == 0 else { return nil }

        return parseNowPlayingJSON(result.stdout)
    }

    /// Sends an explicit pause command (MRMediaRemoteSendCommand kMRPause = 1).
    func pause() async {
        guard let (scriptPath, libraryPath) = resolvePaths() else { return }
        _ = await runAdapter(
            scriptPath: scriptPath,
            libraryPath: libraryPath,
            command: Self.commandSend,
            arguments: [Self.sendArgPause]
        )
        Logger.audio.info("MediaRemote: sent pause command")
    }

    /// Sends an explicit play command (MRMediaRemoteSendCommand kMRPlay = 0).
    func play() async {
        guard let (scriptPath, libraryPath) = resolvePaths() else { return }
        _ = await runAdapter(
            scriptPath: scriptPath,
            libraryPath: libraryPath,
            command: Self.commandSend,
            arguments: [Self.sendArgPlay]
        )
        Logger.audio.info("MediaRemote: sent play command")
    }

    // MARK: - Resource Resolution

    private func resolvePaths() -> (scriptPath: String, libraryPath: String)? {
        guard let scriptPath = Bundle.main.path(
            forResource: Self.scriptName,
            ofType: Self.scriptExtension,
            inDirectory: Self.resourceSubdirectory
        ) else { return nil }

        guard let libraryPath = Bundle.main.path(
            forResource: Self.libraryName,
            ofType: Self.libraryExtension,
            inDirectory: Self.resourceSubdirectory
        ) else { return nil }

        return (scriptPath, libraryPath)
    }

    // MARK: - Process Execution

    private struct ProcessResult: Sendable {
        let stdout: String
        let exitCode: Int32
    }

    private func runAdapter(
        scriptPath: String,
        libraryPath: String,
        command: String,
        arguments: [String] = []
    ) async -> ProcessResult? {
        let start = ContinuousClock.now
        do {
            let termination = try await ChildProcess.run(
                executableURL: URL(fileURLWithPath: Self.perlPath),
                arguments: [scriptPath, libraryPath, command] + arguments,
                standardError: .discarded,
                timeLimit: Self.adapterTimeLimit
            )
            let stdout = String(data: termination.output, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            Logger.audio.info("runAdapter(\(command)): done (+\(start.duration(to: .now)))")
            return ProcessResult(stdout: stdout, exitCode: termination.status)
        } catch is ChildProcess.TimeLimitExceeded {
            Logger.audio.error("MediaRemote adapter \(command) ran past \(Self.adapterTimeLimit) and was ended")
            return nil
        } catch {
            Logger.audio.error("Failed to run MediaRemote adapter: \(error)")
            return nil
        }
    }

    // MARK: - JSON Parsing

    /// Parses the JSON output from the `get` command. Returns `nil` if the
    /// output is `"null"` (nothing playing) or unparseable.
    private func parseNowPlayingJSON(_ json: String) -> NowPlayingInfo? {
        guard json != "null", !json.isEmpty else { return nil }

        guard let data = json.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            Logger.audio.warning("Failed to parse MediaRemote get output: \(json)")
            return nil
        }

        guard let playing = dict["playing"] as? Bool else { return nil }

        return NowPlayingInfo(
            isPlaying: playing,
            title: dict["title"] as? String,
            bundleIdentifier: dict["bundleIdentifier"] as? String
        )
    }
}
