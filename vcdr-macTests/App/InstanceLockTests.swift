import Foundation
import Testing
@testable import vcdr_mac

/// One VCDR process at a time: the instance lock is held by one open of its
/// file, and a launch asks the running VCDR to quit and waits for the lock.
@Suite("Instance lock")
struct InstanceLockTests {

    private static let shortTimeLimit: TimeInterval = 0.3
    private static let pollingInterval: TimeInterval = 0.01

    private enum Outcome: Equatable {
        case held, lockUnavailable, refused
    }

    private static func outcome(of claim: InstanceHandOver.Claim) -> Outcome {
        switch claim {
        case .held: .held
        case .lockUnavailable: .lockUnavailable
        case .refused: .refused
        }
    }

    private static func temporaryLockURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr-instance-lock-\(UUID().uuidString)")
            .appendingPathComponent(InstanceLock.fileName)
    }

    private static func claim(
        _ url: URL,
        askToQuit: () -> Void = {},
        forceToQuit: () -> Void = {}
    ) -> InstanceHandOver.Claim {
        InstanceHandOver.claim(
            lockURL: url,
            askToQuit: askToQuit,
            forceToQuit: forceToQuit,
            timeLimit: shortTimeLimit,
            forcedTimeLimit: shortTimeLimit,
            pollingInterval: pollingInterval
        )
    }

    @Test("A second open of the lock file cannot take the lock until the first lets go")
    func secondOpenWaitsForTheFirst() {
        let url = Self.temporaryLockURL()

        var first: InstanceHandOver.Claim? = Self.claim(url)
        #expect(first.map(Self.outcome) == .held)
        #expect(Self.outcome(of: Self.claim(url)) == .refused)

        first = nil
        #expect(Self.outcome(of: Self.claim(url)) == .held)
    }

    @Test("A launch asks other VCDRs to quit even when the lock is free, because an older one holds none")
    func launchAsksEvenWhenTheLockIsFree() {
        var quitRequests = 0

        let claimed = Self.claim(Self.temporaryLockURL(), askToQuit: { quitRequests += 1 })

        #expect(quitRequests == 1)
        #expect(Self.outcome(of: claimed) == .held)
    }

    @Test("A launch that finds the lock held asks once, and takes the lock when the holder quits")
    func launchTakesTheLockWhenTheHolderQuits() {
        let url = Self.temporaryLockURL()
        var holder: InstanceHandOver.Claim? = Self.claim(url)
        var quitRequests = 0

        let claimed = Self.claim(url, askToQuit: {
            quitRequests += 1
            holder = nil
        })

        #expect(holder == nil)
        #expect(quitRequests == 1)
        #expect(Self.outcome(of: claimed) == .held)
    }

    @Test("A launch whose holder ignores the ask forces it to quit, and takes the lock")
    func launchForcesAHolderThatStays() {
        let url = Self.temporaryLockURL()
        var holder: InstanceHandOver.Claim? = Self.claim(url)

        let claimed = Self.claim(url, forceToQuit: { holder = nil })

        #expect(holder == nil)
        #expect(Self.outcome(of: claimed) == .held)
    }

    @Test("A launch whose holder survives being forced to quit is refused")
    func launchIsRefusedWhenTheHolderSurvives() {
        let url = Self.temporaryLockURL()
        let holder = Self.claim(url)
        var forcedQuits = 0

        let claimed = Self.claim(url, forceToQuit: { forcedQuits += 1 })

        #expect(Self.outcome(of: holder) == .held)
        #expect(forcedQuits == 1)
        #expect(Self.outcome(of: claimed) == .refused)
    }

    @Test("A lock file that cannot be opened lets VCDR run without the lock, at once")
    func unopenableLockFileRunsWithoutTheLock() throws {
        let blocker = FileManager.default.temporaryDirectory.appendingPathComponent("vcdr-not-a-folder-\(UUID().uuidString)")
        try Data().write(to: blocker)
        defer { try? FileManager.default.removeItem(at: blocker) }
        var forcedQuits = 0

        let claimed = Self.claim(blocker.appendingPathComponent(InstanceLock.fileName), forceToQuit: { forcedQuits += 1 })

        #expect(Self.outcome(of: claimed) == .lockUnavailable)
        #expect(forcedQuits == 0)
    }
}
