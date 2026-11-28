import Foundation
import OSLog

/// Runs an AppleScript through `osascript` and returns what it printed. A
/// script still running after `timeLimit` is ended, and returns nil.
struct AppleScriptRunner: Sendable {
    private static let osascriptPath = "/usr/bin/osascript"

    let timeLimit: Duration

    func run(_ source: String) async -> String? {
        do {
            let termination = try await ChildProcess.run(
                executableURL: URL(fileURLWithPath: Self.osascriptPath),
                arguments: ["-e", source],
                standardError: .discarded,
                timeLimit: timeLimit
            )
            return String(data: termination.output, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        } catch is ChildProcess.TimeLimitExceeded {
            Logger.audio.error("osascript ran past \(timeLimit) and was ended")
            return nil
        } catch {
            Logger.audio.error("Failed to run osascript: \(error)")
            return nil
        }
    }
}
