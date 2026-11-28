import Foundation
import OSLog

/// Shared utility for running bash commands with text input via $VCDR_TEXT.
/// Used by both the processing pipeline (mode's bash script) and output
/// destinations (bash script destinations).
enum BashRunner {

    // MARK: - Constants

    private static let textPlaceholder = "{}"
    private static let textEnvironmentVariable = "VCDR_TEXT"
    private static let dictationEnvironmentVariable = "VCDR_DICTATION"
    private static let shellPath = "/bin/bash"

    // MARK: - Private Helpers

    private static func resolveCommand(_ command: String) -> String {
        command.replacingOccurrences(of: textPlaceholder, with: "$\(textEnvironmentVariable)")
    }

    private static func buildEnvironment(
        text: String,
        extraEnvironment: [String: String]
    ) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env[textEnvironmentVariable] = text
        env[dictationEnvironmentVariable] = text
        for (key, value) in extraEnvironment {
            env[key] = value
        }
        return env
    }

    /// Runs a bash command with the given text passed as $VCDR_TEXT environment variable.
    /// The `{}` placeholder in the command is replaced with `$VCDR_TEXT`.
    ///
    /// Environment variables:
    /// - `$VCDR_TEXT`: The input text
    /// - `$VCDR_DICTATION`: Alias for `$VCDR_TEXT`
    ///
    /// Returns the command's stdout as a String. The command runs as long as
    /// it needs; cancelling the calling task ends it and the processes it
    /// started, and throws `CancellationError`.
    @discardableResult
    static func run(
        command: String,
        text: String,
        extraEnvironment: [String: String] = [:]
    ) async throws -> String {
        let resolvedCommand = resolveCommand(command)

        if !extraEnvironment.isEmpty {
            Logger.actions.info("Executing bash command with extra env: \(extraEnvironment)")
        } else {
            Logger.actions.info("Executing bash command")
        }

        let termination: ChildProcess.Termination
        do {
            termination = try await ChildProcess.run(
                executableURL: URL(fileURLWithPath: shellPath),
                arguments: ["-c", resolvedCommand],
                environment: buildEnvironment(text: text, extraEnvironment: extraEnvironment),
                standardError: .mergedIntoOutput
            )
        } catch is CancellationError {
            Logger.actions.info("Bash command cancelled")
            throw CancellationError()
        } catch {
            Logger.actions.error("Failed to run command: \(error)")
            throw ActionError.executionFailed(error.localizedDescription)
        }

        let terminationStatus = termination.status
        let output = String(data: termination.output, encoding: .utf8) ?? ""

        if terminationStatus == 0 {
            Logger.actions.info("Command succeeded")
            return output
        } else {
            Logger.actions.error("Command failed with status \(terminationStatus): \(output)")
            throw ActionError.executionFailed("Exit code \(terminationStatus): \(output)")
        }
    }
}
