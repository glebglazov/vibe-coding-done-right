import Foundation
import OSLog

/// Decides when the app explains Full Access, and at which step.
///
/// The step always comes from iOS. iOS ends the app when the user changes Full
/// Access, so nothing here can count on staying in memory while the user is in
/// Settings: what must survive that trip is in `UserDefaults`.
@MainActor
@Observable
final class KeyboardSetup {
    // MARK: - Constants

    static let introducedKey = "keyboard_setup_introduced"
    static let settingsOpenedKey = "keyboard_setup_settings_opened"

    /// Nil until the first read, so the card does not flash for a user who needs no setup.
    private(set) var access: KeyboardAccess?
    var isSheetPresented = false
    private var isCardClosed = false

    @ObservationIgnored private let reader: any KeyboardAccessReader
    @ObservationIgnored private let userDefaults: UserDefaults
    /// The setup page inside Settings is up. A sheet on top of it would show the same steps twice.
    @ObservationIgnored private var isPageVisible = false

    init(reader: any KeyboardAccessReader, userDefaults: UserDefaults = .standard) {
        self.reader = reader
        self.userDefaults = userDefaults
    }

    var showsCard: Bool {
        guard let access else { return false }
        return access != .ready && !isCardClosed
    }

    // MARK: - App lifecycle

    /// The user opened VCDR, or came back to it. During a run the sheet waits for a
    /// later visit, because it would cover STOP.
    func appBecameActive(isRunActive: Bool) {
        let current = reader.read()
        access = current
        Logger.app.info("Keyboard setup: access=\(String(describing: current))")
        guard !isRunActive, !isPageVisible, !isSheetPresented else { return }
        if current == .ready {
            isSheetPresented = userDefaults.bool(forKey: Self.settingsOpenedKey)
        } else if !userDefaults.bool(forKey: Self.introducedKey) {
            userDefaults.set(true, forKey: Self.introducedKey)
            isSheetPresented = true
        }
    }

    /// The card comes back on the next visit.
    func appEnteredBackground() {
        isCardClosed = false
    }

    /// A start from the keyboard proves that the user needs no more help.
    func keyboardStartedRun() {
        isSheetPresented = false
        userDefaults.set(false, forKey: Self.settingsOpenedKey)
    }

    // MARK: - User actions

    func openFromCard() {
        isSheetPresented = true
    }

    func closeCard() {
        isCardClosed = true
    }

    /// Remembered so that the next launch can tell a user who has just finished the
    /// setup from one whose keyboard always worked.
    func willOpenSettings() {
        userDefaults.set(true, forKey: Self.settingsOpenedKey)
    }

    func pageAppeared() {
        isPageVisible = true
    }

    func pageDisappeared() {
        isPageVisible = false
        finishIfReady()
    }

    /// The "ready" step shows one time.
    func finishIfReady() {
        guard access == .ready else { return }
        userDefaults.set(false, forKey: Self.settingsOpenedKey)
    }
}
