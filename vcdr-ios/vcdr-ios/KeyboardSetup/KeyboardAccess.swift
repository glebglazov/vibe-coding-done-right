import Foundation
import KeyboardKit

/// How far the user is on the way to START in the VCDR keyboard.
enum KeyboardAccess: Equatable {
    /// The VCDR keyboard is off in iOS Settings.
    case keyboardOff
    /// The keyboard types, but it cannot write to the App Group, so START cannot reach the app.
    case fullAccessOff
    case ready
}

@MainActor
protocol KeyboardAccessReader {
    func read() -> KeyboardAccess
}

/// Asks iOS for the list of active keyboards, and an input view controller for Full
/// Access. Apple documents that second answer only for a keyboard; KeyboardKit
/// relies on it in the app too.
struct SystemKeyboardAccessReader: KeyboardAccessReader, KeyboardStatusInspector {
    // MARK: - Constants

    /// Built from the app's own ID, because an install with another Apple team changes both.
    private static let keyboardBundleID = (Bundle.main.bundleIdentifier ?? "") + ".keyboard"

    func read() -> KeyboardAccess {
        guard isKeyboardEnabled(withBundleId: Self.keyboardBundleID) else { return .keyboardOff }
        return isFullAccessEnabled ? .ready : .fullAccessOff
    }
}
