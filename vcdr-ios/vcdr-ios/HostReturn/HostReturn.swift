import Foundation
import Observation
import OSLog

/// Sends the user back to the app they were typing in after the keyboard's
/// Deep-Link Fallback opened VCDR to record. The Recording Run keeps
/// Capturing in the background, so the next keyboard tap stops it in place.
/// Every path that does not return leaves the user in VCDR, as before.
@MainActor
@Observable
final class HostReturn {
    // MARK: - Constants

    private static let millisecondsPerSecond: Double = 1000
    /// Diagnostics switch: off keeps the user in VCDR after a keyboard start.
    static let enabledKey = "hostReturnEnabled"

    @ObservationIgnored private let ownBundleID: String
    @ObservationIgnored private let runProgress: @MainActor () -> HostReturnRunProgress
    @ObservationIgnored private let openURL: @MainActor (URL) async -> Bool
    @ObservationIgnored private let isEnabled: () -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var attempt: Task<Void, Never>?
    private var deadlinePassed = false

    init(
        ownBundleID: String,
        runProgress: @escaping @MainActor () -> HostReturnRunProgress,
        openURL: @escaping @MainActor (URL) async -> Bool,
        isEnabled: @escaping () -> Bool = { UserDefaults.standard.object(forKey: HostReturn.enabledKey) as? Bool ?? true },
        now: @escaping () -> Date = Date.init
    ) {
        self.ownBundleID = ownBundleID
        self.runProgress = runProgress
        self.openURL = openURL
        self.isEnabled = isEnabled
        self.now = now
    }

    isolated deinit {
        attempt?.cancel()
    }

    /// Call when the `record` deep link arrives, after the coordinator has
    /// marked the run Arming. A repeated link joins the attempt in flight.
    func recordDeepLinkArrived(from host: HostBundleID?) {
        guard isEnabled() else {
            Logger.app.notice("Host Return: off in Diagnostics Settings")
            return
        }
        guard attempt == nil else {
            Logger.app.info("Host Return: an attempt is already in flight")
            return
        }
        let arrivedAt = now()
        guard let host, !host.belongs(toApp: ownBundleID) else {
            log(.hostUnknown, host: host, since: arrivedAt)
            return
        }
        guard let url = HostReturnURLs.url(for: host) else {
            log(.noURL, host: host, since: arrivedAt)
            return
        }
        deadlinePassed = false
        attempt = Task { [weak self] in
            await self?.goBack(to: host, by: url, arrivedAt: arrivedAt)
            self?.attempt = nil
        }
    }

    private func goBack(to host: HostBundleID, by url: URL, arrivedAt: Date) async {
        let deadline = Task { [weak self] in
            guard (try? await Task.sleep(for: HostReturnDecision.deadline)) != nil else { return }
            self?.deadlinePassed = true
        }
        defer { deadline.cancel() }

        let inputs = Observations { @MainActor [self] in
            HostReturnInputs(run: runProgress(), deadlinePassed: deadlinePassed)
        }
        for await current in inputs {
            switch HostReturnDecision.step(for: current) {
            case .wait:
                continue
            case .stay(let outcome):
                log(outcome, host: host, since: arrivedAt)
            case .open:
                log(await openURL(url) ? .returned : .openFailed, host: host, since: arrivedAt)
            }
            return
        }
    }

    private func log(_ outcome: HostReturnOutcome, host: HostBundleID?, since arrivedAt: Date) {
        let waitedMs = Int(now().timeIntervalSince(arrivedAt) * Self.millisecondsPerSecond)
        Logger.app.notice(
            "Host Return host=\(host?.rawValue ?? "none") outcome=\(outcome.rawValue) waitedMs=\(waitedMs)"
        )
    }
}
