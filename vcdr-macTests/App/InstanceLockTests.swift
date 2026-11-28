import Foundation
import Testing
@testable import vcdr_mac

/// One VCDR process at a time: the instance lock is held by one open of its
/// file, and a launch that finds it held waits for it to come free.
@Suite("Instance lock")
struct InstanceLockTests {

    private static let shortTimeLimit: Duration = .milliseconds(300)
    private static let pollingInterval: Duration = .milliseconds(10)

    private static func temporaryLockURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr-instance-lock-\(UUID().uuidString)")
            .appendingPathComponent(InstanceLock.fileName)
    }

    @Test("A second open of the lock file cannot take the lock until the first lets go")
    func secondOpenWaitsForTheFirst() {
        let url = Self.temporaryLockURL()

        var first = InstanceLock.tryAcquire(at: url)
        #expect(first != nil)
        #expect(InstanceLock.tryAcquire(at: url) == nil)

        first = nil
        #expect(InstanceLock.tryAcquire(at: url) != nil)
    }

    @Test("A launch that finds the lock held asks once, and takes the lock when the holder quits")
    func launchTakesTheLockWhenTheHolderQuits() {
        let url = Self.temporaryLockURL()
        var holder = InstanceLock.tryAcquire(at: url)
        var quitRequests = 0

        let claimed = InstanceHandOver.claim(
            lockURL: url,
            askToQuit: {
                quitRequests += 1
                holder = nil
            },
            timeLimit: Self.shortTimeLimit,
            pollingInterval: Self.pollingInterval
        )

        #expect(holder == nil)
        #expect(quitRequests == 1)
        #expect(claimed != nil)
    }

    @Test("A launch whose holder never quits gets no lock")
    func launchGetsNoLockWhenTheHolderStays() {
        let url = Self.temporaryLockURL()
        let holder = InstanceLock.tryAcquire(at: url)

        let claimed = InstanceHandOver.claim(
            lockURL: url,
            askToQuit: {},
            timeLimit: Self.shortTimeLimit,
            pollingInterval: Self.pollingInterval
        )

        #expect(holder != nil)
        #expect(claimed == nil)
    }
}
