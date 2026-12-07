import Foundation

/// iOS AI provider selection. Cloud backends come from the shared seam; Apple
/// remains an iOS-only backend registered when AFM is available.
enum AIProvider: RawRepresentable, Codable, Hashable, Sendable {
    case cloud(CloudAIBackend)
    case apple

    static let anthropic = AIProvider.cloud(.anthropic)
    static let openai = AIProvider.cloud(.openai)
    static let gemini = AIProvider.cloud(.gemini)
    static let openrouter = AIProvider.cloud(.openrouter)

    init?(rawValue: String) {
        if let cloud = CloudAIBackend(rawValue: rawValue) {
            self = .cloud(cloud)
        } else if rawValue == "apple" {
            self = .apple
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .cloud(let backend): backend.rawValue
        case .apple: "apple"
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        guard let provider = Self(rawValue: rawValue) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown AI provider: \(rawValue)"
            )
        }
        self = provider
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    var displayName: String {
        switch self {
        case .cloud(let backend): backend.displayName
        case .apple: "Apple"
        }
    }

    var requiresAPIKey: Bool {
        switch self {
        case .cloud: true
        case .apple: false
        }
    }

    var apiKeyVariableName: String {
        switch self {
        case .cloud(let backend): backend.apiKeyVariableName
        case .apple: ""
        }
    }

    /// Whether this provider is ready to use: a cloud provider needs an API key and
    /// the user's permission to send it text; Apple needs AFM on this device.
    @MainActor
    var isConfigured: Bool {
        switch self {
        case .cloud(let backend):
            !AIProcessingSettings.apiKey(for: self).isEmpty
                && AISharingConsent.current.isAllowed(for: backend)
        case .apple: AIProcessingSettings.isAFMAvailable
        }
    }

    /// Providers that are configured and available for selection.
    @MainActor
    static var configuredProviders: [AIProvider] {
        configuredProviders(isAFMAvailable: AIProcessingSettings.isAFMAvailable)
    }

    @MainActor
    static func configuredProviders(isAFMAvailable: Bool) -> [AIProvider] {
        var providers = CloudAIBackend.allCases
            .map(AIProvider.cloud)
            .filter(\.isConfigured)
        if isAFMAvailable {
            providers.append(.apple)
        }
        return providers
    }
}

/// Reads AI processing settings from UserDefaults, and the Provider API keys from the
/// Secret Store through `ProviderKeyStore`. The settings view writes the rest via
/// @AppStorage and the keys through `setAPIKey(_:for:)`; other code reads through these
/// static properties.
enum AIProcessingSettings {
    static let enabledKey = "ai_processing_enabled"
    static let providerKey = "ai_processing_provider"
    static let dictationProviderKey = "ai_processing_dictation_provider"
    static let dictationAfmFallbackKey = "ai_processing_dictation_afm_fallback"
    /// Remembers the user's fallback preference so it can be restored when
    /// switching away from Apple as primary provider.
    static let afmFallbackRememberedKey = "ai_processing_afm_fallback_remembered"

    static var enabled: Bool {
        UserDefaults.standard.bool(forKey: enabledKey)
    }

    /// The AI Provider that AI on calls. The key keeps its Dictation name
    /// because it is a stored id.
    static var provider: AIProvider {
        let raw = UserDefaults.standard.string(forKey: dictationProviderKey) ?? ""
        // Fall back to legacy global provider key for migration
        return AIProvider(rawValue: raw)
            ?? AIProvider(rawValue: UserDefaults.standard.string(forKey: providerKey) ?? "")
            ?? .anthropic
    }

    /// Whether Apple stands behind the Provider when it fails.
    static var appleFallbackEnabled: Bool {
        UserDefaults.standard.bool(forKey: dictationAfmFallbackKey)
    }

    /// Whether Apple Foundation Models are available on this device
    /// (Apple Intelligence enabled + supported hardware + model downloaded).
    /// Reads the cached probe value — see `AFMAvailabilityCache` for why this
    /// is not a direct `SystemLanguageModel.default.isAvailable` lookup.
    @MainActor
    static var isAFMAvailable: Bool {
        AFMAvailabilityCache.shared.isAvailable
    }

    /// The API key for the currently selected provider.
    @MainActor
    static var activeApiKey: String {
        apiKey(for: provider)
    }

    /// The stored API key for a provider, read through the Secret Store seam.
    @MainActor
    static func apiKey(for provider: AIProvider) -> String {
        switch provider {
        case .cloud(let backend): ProviderKeyStore.current.key(for: backend)
        case .apple: ""
        }
    }

    /// The model picked for a cloud provider on its screen. Apple has no choice of model.
    static func model(for provider: AIProvider) -> String {
        switch provider {
        case .cloud(let backend): ProviderModelChoice().model(for: backend)
        case .apple: ""
        }
    }

    /// Stores a cloud backend's API key — the one write path for keys the app holds.
    @MainActor
    static func setAPIKey(_ key: String, for backend: CloudAIBackend) {
        ProviderKeyStore.current.setKey(key, for: backend)
    }

    /// Records the user's answer to sending text to a cloud backend, and tells the
    /// keyboard whether AI on is still available.
    @MainActor
    static func setSharingAllowed(_ isAllowed: Bool, for backend: CloudAIBackend) {
        AISharingConsent.current.setAllowed(isAllowed, for: backend)
        DefaultSettings.setAIConfigured(hasAICapability)
    }

    /// Whether AI processing is fully configured: enabled + provider ready.
    @MainActor
    static var isConfigured: Bool {
        enabled && provider.isConfigured
    }

    /// Whether AI can be used if toggled on: the provider is ready.
    /// Unlike `isConfigured`, does not require the global `enabled` flag.
    /// Used to show/hide the AI Prompt Mode toggle in recording and keyboard.
    @MainActor
    static var hasAICapability: Bool {
        provider.isConfigured
    }
}
