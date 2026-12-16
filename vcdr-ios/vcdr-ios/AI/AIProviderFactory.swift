import Foundation

/// Assembles the `ProviderCascade` that AI on calls from the persisted AI
/// settings: the primary adapter, an optional on-device AFM fallback, and the
/// retry/timeout budget. Owns the budget constants that used to sit on the
/// coordinator.
enum AIProviderFactory {
    /// Time budget for the primary AI provider (including retries).
    static let processingTimeout: Duration = .seconds(5)
    /// Maximum retry attempts for cloud providers within the timeout budget.
    static let cloudMaxAttempts = 3

    @MainActor
    static func make() -> ProviderCascade {
        let provider = AIProcessingSettings.provider
        return make(
            provider: provider,
            apiKey: AIProcessingSettings.apiKey(for: provider),
            model: AIProcessingSettings.model(for: provider),
            reasoning: AIProcessingSettings.reasoningEnabled(for: provider),
            afmFallbackEnabled: AIProcessingSettings.appleFallbackEnabled,
            isAFMAvailable: AIProcessingSettings.isAFMAvailable
        )
    }

    static func make(
        provider: AIProvider,
        apiKey: String,
        model: String,
        reasoning: Bool,
        afmFallbackEnabled: Bool,
        isAFMAvailable: Bool
    ) -> ProviderCascade {
        let primary = provider.makeAdapter(apiKey: apiKey, model: model, reasoning: reasoning)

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

        // Cloud providers retry within the budget; Apple gets a single attempt.
        let maxAttempts = provider.requiresAPIKey ? cloudMaxAttempts : 1

        return ProviderCascade(
            primary: primary,
            fallback: fallback,
            maxAttempts: maxAttempts,
            timeout: processingTimeout
        )
    }
}
