import Foundation
import Testing
@testable import vcdr_mac

/// A bash Processing Type or Output Destination runs as long as it needs, and
/// a cancel ends it together with the processes it started.
@Suite("BashRunner")
@MainActor
struct BashRunnerTests {

    private static let largeOutputByteCount = 200 * 1024
    private static let finishTimeout: Duration = .seconds(10)
    private static let cancelTimeout: Duration = .seconds(5)

    @Test("A command that prints 200 KB finishes and returns all of it")
    func largeOutputFinishes() async throws {
        let pidFile = Self.temporaryFile()
        defer { Self.endProcessGroup(recordedIn: pidFile) }
        let run = RunWatch(command: """
            echo $$ > \(pidFile.path)
            head -c \(Self.largeOutputByteCount) /dev/zero | tr '\\0' a
            """)

        #expect(await waitFor(timeout: Self.finishTimeout) { run.outcome != nil })
        let output = try #require(try run.outcome?.get())
        #expect(output.utf8.count == Self.largeOutputByteCount)
        #expect(output.allSatisfy { $0 == "a" })
    }

    @Test("A cancelled command ends promptly, and so does a process its child started")
    func cancelEndsTheCommandAndItsGrandchild() async throws {
        let childPidFile = Self.temporaryFile()
        let run = RunWatch(command: "bash -c 'sleep 30 & echo $! > \(childPidFile.path); wait' & wait")
        #expect(await waitFor { Self.pid(recordedIn: childPidFile) != nil })
        let childPid = try #require(Self.pid(recordedIn: childPidFile))
        defer { kill(childPid, SIGKILL) }

        run.task.cancel()

        #expect(await waitFor(timeout: Self.cancelTimeout) { run.outcome != nil })
        #expect(throws: CancellationError.self) { try run.outcome?.get() }
        #expect(await waitFor(timeout: Self.cancelTimeout) { kill(childPid, 0) != 0 })
    }

    // MARK: - Helpers

    /// One `BashRunner.run` call, and how it ended once it has.
    @MainActor
    private final class RunWatch {
        private(set) var outcome: Result<String, Error>?
        private(set) var task: Task<Void, Never> = Task {}

        init(command: String) {
            task = Task { [weak self] in
                let outcome: Result<String, Error>
                do {
                    outcome = .success(try await BashRunner.run(command: command, text: ""))
                } catch {
                    outcome = .failure(error)
                }
                self?.outcome = outcome
            }
        }
    }

    private static func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("bash-runner-\(UUID().uuidString)")
    }

    private static func pid(recordedIn file: URL) -> pid_t? {
        guard let text = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        return pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Cleans up after a run that never ended, so a failing test leaves no
    /// process behind. The shell leads its own process group.
    private static func endProcessGroup(recordedIn file: URL) {
        if let pid = pid(recordedIn: file) {
            kill(-pid, SIGKILL)
        }
        try? FileManager.default.removeItem(at: file)
    }
}
