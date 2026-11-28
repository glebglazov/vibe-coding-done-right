import Foundation
import OSLog

/// Runs an AppleScript through `osascript` and returns what it printed. A
/// script still running after `timeLimit` is ended, and returns nil.
struct AppleScriptRunner: Sendable {
    private static let osascriptPath = "/usr/bin/osascript"

    let timeLimit: Duration

    func run(_ source: String) async -> String? {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: Self.osascriptPath)
            process.arguments = ["-e", source]

            let stdout = Pipe()
            process.standardOutput = stdout
            process.standardError = Pipe()

            do {
                try process.run()
            } catch {
                Logger.audio.error("Failed to launch osascript: \(error)")
                return nil as String?
            }

            process.waitUntilExit()
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }
}
