import AppKit
import OSLog

/// The newest VCDR process wins: a launch that finds the lock held asks the
/// running VCDR to quit, and waits for it to let go of the lock.
nonisolated enum InstanceHandOver {

    // MARK: - Constants

    /// How long a launch waits for the running VCDR to quit. It is longer than
    /// `AppDelegate.terminationHandOffTimeLimit`, the time the running VCDR
    /// takes at most to save a recording it holds, so a quit that saves still
    /// hands over.
    static let quitTimeLimit: Duration = .seconds(15)
    static let lockPollingInterval: Duration = .milliseconds(100)

    /// Takes `lockURL`. When another process holds it, calls `askToQuit` once
    /// and waits up to `timeLimit` for the lock to come free. Nil when it never
    /// does. Blocks the calling thread: it runs before the app has a window or
    /// a run loop that could stall.
    static func claim(
        lockURL: URL,
        askToQuit: () -> Void,
        timeLimit: Duration = quitTimeLimit,
        pollingInterval: Duration = lockPollingInterval
    ) -> InstanceLock? {
        if let lock = InstanceLock.tryAcquire(at: lockURL) { return lock }

        Logger.app.info("Another VCDR is running; asking it to quit")
        askToQuit()
        let deadline = ContinuousClock.now + timeLimit
        while ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: pollingInterval.timeInterval)
            if let lock = InstanceLock.tryAcquire(at: lockURL) { return lock }
        }
        return InstanceLock.tryAcquire(at: lockURL)
    }

    /// Asks every other running app with this app's bundle ID to quit.
    static func askOtherInstancesToQuit() {
        guard let bundleID = Bundle.main.bundleIdentifier else { return }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        where app.processIdentifier != ownPID {
            app.terminate()
        }
    }
}

private extension Duration {
    nonisolated static let attosecondsPerSecond: Double = 1e18

    /// `Thread.sleep` takes seconds.
    nonisolated var timeInterval: TimeInterval {
        let (seconds, attoseconds) = components
        return TimeInterval(seconds) + TimeInterval(attoseconds) / Self.attosecondsPerSecond
    }
}
