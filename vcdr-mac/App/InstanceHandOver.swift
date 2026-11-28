import AppKit
import OSLog

/// The newest VCDR process wins: a launch asks every running VCDR to quit,
/// and waits for the one holding the lock to let go of it.
nonisolated enum InstanceHandOver {

    /// How a launch stands once the running VCDR has had its chance to quit.
    enum Claim {
        /// This process holds the lock.
        case held(InstanceLock)
        /// The lock file cannot be opened, so no process can hold it. This
        /// one runs without it.
        case lockUnavailable
        /// Another VCDR still holds the lock after it was forced to quit.
        case refused
    }

    // MARK: - Constants

    /// How long a launch waits for the running VCDR to quit. It is longer than
    /// `AppDelegate.terminationHandOffTimeLimit`, the time the running VCDR
    /// takes at most to save a recording it holds, so a quit that saves still
    /// hands over.
    static let quitTimeLimit: TimeInterval = 15
    /// How long a launch waits for a VCDR it forced to quit to let go.
    static let forcedQuitTimeLimit: TimeInterval = 2
    static let lockPollingInterval: TimeInterval = 0.1

    /// Takes `lockURL`. Calls `askToQuit` once, then waits up to `timeLimit`
    /// for the lock; a holder still there is forced to quit, and waited for
    /// up to `forcedTimeLimit`. Blocks the calling thread: it runs before the
    /// app has a window or a run loop that could stall.
    static func claim(
        lockURL: URL,
        askToQuit: () -> Void,
        forceToQuit: () -> Void,
        timeLimit: TimeInterval = quitTimeLimit,
        forcedTimeLimit: TimeInterval = forcedQuitTimeLimit,
        pollingInterval: TimeInterval = lockPollingInterval
    ) -> Claim {
        // A VCDR built before the lock holds none, so it is asked even when
        // the lock is free.
        askToQuit()
        if let claim = waitForLock(at: lockURL, until: Date(timeIntervalSinceNow: timeLimit), pollingInterval: pollingInterval) {
            return claim
        }
        Logger.app.warning("The running VCDR did not quit in time; forcing it to quit")
        forceToQuit()
        return waitForLock(at: lockURL, until: Date(timeIntervalSinceNow: forcedTimeLimit), pollingInterval: pollingInterval)
            ?? .refused
    }

    /// Asks every other running app with this app's bundle ID to quit.
    static func askOtherInstancesToQuit() {
        for app in otherInstances {
            Logger.app.info("Asking the VCDR with process \(app.processIdentifier) to quit")
            app.terminate()
        }
    }

    /// Quits every other running app with this app's bundle ID at once.
    static func forceOtherInstancesToQuit() {
        otherInstances.forEach { $0.forceTerminate() }
    }

    private static var otherInstances: [NSRunningApplication] {
        guard let bundleID = Bundle.main.bundleIdentifier else { return [] }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ownPID }
    }

    /// Nil when the lock is still busy at `deadline`.
    private static func waitForLock(at url: URL, until deadline: Date, pollingInterval: TimeInterval) -> Claim? {
        while true {
            switch InstanceLock.tryAcquire(at: url) {
            case .acquired(let lock):
                return .held(lock)
            case .unavailable(let error):
                Logger.app.error("Cannot open the instance lock (\(String(cString: strerror(error)))); running without it")
                return .lockUnavailable
            case .busy:
                guard Date() < deadline else { return nil }
                Thread.sleep(until: min(Date(timeIntervalSinceNow: pollingInterval), deadline))
            }
        }
    }
}
