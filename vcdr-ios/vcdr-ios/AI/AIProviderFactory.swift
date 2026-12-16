import Foundation

/// Assembles the `ProviderCascade` that AI on calls from the persisted AI
/// settings: the primary adapter, an optional on-device AFM fallback, and the
/// retry and time limits. Owns the budget constants that used to sit on the
/// coordinator.
enum AIProviderFactory {
    /// The longest wait for the first text of the AI response, over all
    /// attempts. A spent limit lets the caller substitute the local transcript.
    static let firstTextTimeout: Duration = .seconds(5)
    /// The longest wait for the next part of a response that is coming in, so
    /// a long dictation gets the time it needs while a stalled one fails fast.
    static let gapTimeout: Duration = .seconds(3)
    /// Maximum retry attempts for cloud providers within the first-text limit.
    static let cloudMaxAttempts = 3

    @MainActor
    static func make() -> ProviderCascade {
        let provider = AIProcessingSettings.provider
        return make(
            provider: provider,
            apiKey: AIProcessingSettings.apiKey(for: provider),
            model: AIProcessingSettings.model(for: provider),
            afmFallbackEnabled: AIProcessingSettings.appleFallbackEnabled,
            isAFMAvailable: AIProcessingSettings.isAFMAvailable
        )
    }

    static func make(
        provider: AIProvider,
        apiKey: String,
        model: String,
        afmFallbackEnabled: Bool,
        isAFMAvailable: Bool
    ) -> ProviderCascade {
        let primary = provider.makeAdapter(apiKey: apiKey, model: model)

        // AFM fallback only when a cloud provider is primary, the fallback is
        // enabled for this mode, and AFM is actually available on-device —
        // matching the prior `provider != .apple` cascade rule.
        let fallback: (any LLMAdapter)?
        if provider != .apple,
           afmFallbackEnabled,
           isAFMAvailable {
            fallback = AppleAFMProvider()
        } else {
            fallback = nil
        }

        // Cloud providers retry within the first-text limit; Apple gets a single attempt.
        let maxAttempts = provider.requiresAPIKey ? cloudMaxAttempts : 1

        return ProviderCascade(
            primary: primary,
            fallback: fallback,
            maxAttempts: maxAttempts,
            firstTextTimeout: firstTextTimeout,
            gapTimeout: gapTimeout
        )
    }
}
