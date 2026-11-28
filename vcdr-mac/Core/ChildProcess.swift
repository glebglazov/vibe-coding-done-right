import Foundation
import os

/// Runs a program to its end for a caller that only awaits the result: its
/// output, and how it exited.
///
/// The output is read while the program runs, so a program that prints more
/// than a pipe holds still ends. The wait runs on a GCD thread, not on the
/// cooperative pool (`withThrowingBlockingTask`, ADR-0003). Cancelling the
/// awaiting task ends the program and every process it started, then throws
/// `CancellationError`. A program given a time limit is ended the same way
/// when it runs past it, and the run throws `TimeLimitExceeded`.
nonisolated enum ChildProcess {

    /// Where the program's standard error goes.
    enum StandardError: Sendable {
        /// Into the output the caller gets back.
        case mergedIntoOutput
        case discarded
    }

    struct Termination: Sendable {
        let status: Int32
        let output: Data
    }

    struct TimeLimitExceeded: Error {}

    static func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        standardError: StandardError,
        timeLimit: Duration? = nil
    ) async throws -> Termination {
        guard let timeLimit else {
            return try await runToEnd(
                executableURL: executableURL, arguments: arguments,
                environment: environment, standardError: standardError
            )
        }
        return try await withThrowingTaskGroup(of: Termination?.self) { group in
            group.addTask {
                try await runToEnd(
                    executableURL: executableURL, arguments: arguments,
                    environment: environment, standardError: standardError
                )
            }
            group.addTask {
                try await Task.sleep(for: timeLimit)
                return nil
            }
            // Whichever comes second is cancelled: a late program is ended.
            defer { group.cancelAll() }
            guard let termination = try await group.next() ?? nil else {
                throw TimeLimitExceeded()
            }
            return termination
        }
    }

    private static func runToEnd(
        executableURL: URL,
        arguments: [String],
        environment: [String: String]?,
        standardError: StandardError
    ) async throws -> Termination {
        let group = ProcessGroup()
        let termination = try await withTaskCancellationHandler {
            try await withThrowingBlockingTask(qos: DispatchQoS.QoSClass(Task.currentPriority)) {
                let process = Process()
                process.executableURL = executableURL
                process.arguments = arguments
                if let environment {
                    process.environment = environment
                }
                let output = Pipe()
                process.standardOutput = output
                process.standardError = standardError == .mergedIntoOutput ? output : FileHandle.nullDevice
                process.standardInput = FileHandle.nullDevice
                let exited = DispatchSemaphore(value: 0)
                process.terminationHandler = { _ in exited.signal() }

                try process.run()
                group.started(leader: process.processIdentifier)
                // To the end of the output first: a program blocked on a
                // full pipe never exits.
                let data = output.fileHandleForReading.readDataToEndOfFile()
                exited.wait()
                group.finished()
                return Termination(status: process.terminationStatus, output: data)
            }
        } onCancel: {
            group.end()
        }
        try Task.checkCancellation()
        return termination
    }
}

/// The process group a `ChildProcess` program leads. `Process` starts each
/// program as the leader of a new group, so a signal to the group reaches the
/// program and everything it started that stayed in that group.
private nonisolated final class ProcessGroup: Sendable {

    private enum State {
        case notStarted
        case cancelledBeforeStart
        case running(leader: pid_t)
        case ending(leader: pid_t)
        case finished
    }

    /// How long a program has to exit on SIGTERM before the whole group gets
    /// SIGKILL. A script may trap SIGTERM to clean up; it may not keep a cancel
    /// waiting.
    private static let terminationGracePeriod: Duration = .seconds(2)

    private let state = OSAllocatedUnfairLock(initialState: State.notStarted)

    func started(leader: pid_t) {
        let endsAtOnce = state.withLock { state in
            if case .cancelledBeforeStart = state {
                state = .ending(leader: leader)
                return true
            }
            state = .running(leader: leader)
            return false
        }
        if endsAtOnce {
            terminate(leader)
        }
    }

    func end() {
        let leader: pid_t? = state.withLock { state in
            switch state {
            case .notStarted:
                state = .cancelledBeforeStart
                return nil
            case .running(let leader):
                state = .ending(leader: leader)
                return leader
            case .cancelledBeforeStart, .ending, .finished:
                return nil
            }
        }
        if let leader {
            terminate(leader)
        }
    }

    /// Called once the program has exited and its output is closed, so the
    /// group id is never signalled after the system may reuse it.
    func finished() {
        state.withLock { $0 = .finished }
    }

    private func terminate(_ leader: pid_t) {
        Darwin.kill(-leader, SIGTERM)
        Task {
            try? await Task.sleep(for: Self.terminationGracePeriod)
            self.killIfStillEnding(leader)
        }
    }

    private func killIfStillEnding(_ leader: pid_t) {
        state.withLock { state in
            if case .ending(let current) = state, current == leader {
                Darwin.kill(-leader, SIGKILL)
            }
        }
    }
}
