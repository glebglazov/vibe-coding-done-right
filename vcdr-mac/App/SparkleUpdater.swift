import Foundation
import Observation
import OSLog
import Sparkle

/// What the menu needs to offer "Check for Updates…": whether this build can
/// update itself at all, and whether a check may start now.
protocol AppUpdating: AnyObject {
    var isAvailable: Bool { get }
    var canCheckForUpdates: Bool { get }
    func checkForUpdates()
}

/// Sparkle's standard updater. It reads the appcast at `SUFeedURL` and installs
/// only an update signed with the private half of `SUPublicEDKey`. A build whose
/// key is empty (every build until the key is in the project) never starts
/// Sparkle, so a Debug build cannot replace itself with a release.
@Observable
final class SparkleUpdater: AppUpdating {
    // MARK: - Constants

    private static let publicKeyInfoKey = "SUPublicEDKey"

    private(set) var canCheckForUpdates = false
    @ObservationIgnored private let controller: SPUStandardUpdaterController?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?

    var isAvailable: Bool { controller != nil }

    init(bundle: Bundle = .main) {
        let publicKey = bundle.object(forInfoDictionaryKey: Self.publicKeyInfoKey) as? String ?? ""
        guard !publicKey.isEmpty else {
            controller = nil
            Logger.updates.info("No Sparkle public key in this build; updates are off")
            return
        }
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        // Sparkle changes canCheckForUpdates on the main thread, for example while
        // a check runs, so the menu item follows it without polling.
        canCheckObservation = controller.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] updater, _ in
            MainActor.assumeIsolated {
                self?.canCheckForUpdates = updater.canCheckForUpdates
            }
        }
    }

    func checkForUpdates() {
        controller?.checkForUpdates(nil)
    }
}
