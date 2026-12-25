import Foundation

/// Whether the user allowed VCDR to send text to each cloud AI provider. App Review
/// guideline 5.1.2(i) wants this permission before personal data goes to a third-party
/// AI, so a provider with a key but no permission is not configured, and AI on does
/// not call it.
///
/// The answer stays on this device. A key can arrive from the Mac through the synced
/// keychain, but the permission must come from the person who uses this device.
@MainActor
@Observable
final class AISharingConsent {
    // MARK: - Constants

    private static let keyPrefix = "ai_sharing_allowed_"

    /// The instance the settings seam reads. The suites replace it with one over a
    /// throwaway defaults suite.
    static var current = AISharingConsent()

    @ObservationIgnored private let userDefaults: UserDefaults
    private var allowed: Set<CloudAIBackend>

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
        allowed = Set(CloudAIBackend.allCases.filter {
            userDefaults.bool(forKey: Self.storageKey(for: $0))
        })
    }

    func isAllowed(for backend: CloudAIBackend) -> Bool {
        allowed.contains(backend)
    }

    func setAllowed(_ isAllowed: Bool, for backend: CloudAIBackend) {
        if isAllowed {
            allowed.insert(backend)
        } else {
            allowed.remove(backend)
        }
        userDefaults.set(isAllowed, forKey: Self.storageKey(for: backend))
    }

    private static func storageKey(for backend: CloudAIBackend) -> String {
        keyPrefix + backend.rawValue
    }
}
