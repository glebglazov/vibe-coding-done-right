import Foundation

/// The model each Cloud AI Backend is asked for, as picked on the provider's
/// screen. One model per backend, kept on this device only: the Mac and the
/// phone each keep their own pick. A backend with no pick gets its
/// `defaultModel`.
struct ProviderModelChoice: Sendable {
    nonisolated(unsafe) private let userDefaults: UserDefaults

    init(userDefaults: UserDefaults = .standard) {
        self.userDefaults = userDefaults
    }

    func model(for backend: CloudAIBackend) -> String {
        let picked = userDefaults.string(forKey: Self.storageKey(for: backend)) ?? ""
        return picked.isEmpty ? backend.defaultModel : picked
    }

    func setModel(_ model: String, for backend: CloudAIBackend) {
        userDefaults.set(model, forKey: Self.storageKey(for: backend))
    }

    /// Named like the backend's API key item, so both platforms read the same entry.
    private static func storageKey(for backend: CloudAIBackend) -> String {
        "ai_processing_\(backend.rawValue)_model"
    }
}
