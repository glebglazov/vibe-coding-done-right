import Foundation

/// Assembles the provider cascade for a macOS AI mode: primary adapter,
/// optional fallback, retry budget, and time limits.
enum AIProviderFactory {
    // MARK: - Constants

    /// The longest wait for the first text of the AI response, over all
    /// attempts. A spent limit lets the caller substitute the local transcript.
    static let firstTextTimeout: Duration = .seconds(5)
    /// The longest wait for the next part of a response that is coming in, so
    /// a long dictation gets the time it needs while a stalled one fails fast.
    static let gapTimeout: Duration = .seconds(3)
    /// Cloud providers get bounded retries within the first-text limit.
    static let cloudMaxAttempts = 3
    /// On-device providers should not retry, if one is added later.
    static let onDeviceMaxAttempts = 1

    /// Builds the cascade for `mode`, using the AI Provider's stored API key directly
    /// and the model picked for that provider.
    /// The key is the AI Provider's single source of truth — never resolved from a
    /// Variable. See `docs/adr/0001-ai-provider-key-source-of-truth.md`.
    static func make(
        for mode: Mode,
        apiKey: String,
        model: String
    ) -> ProviderCascade {
        let provider = mode.aiProvider
        let primary = provider.makeAdapter(apiKey: apiKey, model: model)

        return ProviderCascade(
            primary: primary,
            fallback: fallbackProvider(for: mode),
            maxAttempts: maxAttempts(for: provider),
            firstTextTimeout: firstTextTimeout,
            gapTimeout: gapTimeout
        )
    }

    private static func fallbackProvider(
        for _: Mode
    ) -> (any LLMAdapter)? {
        nil
    }

    private static func maxAttempts(for provider: AIProvider) -> Int {
        switch provider {
        case .anthropic, .openai, .gemini, .openrouter:
            cloudMaxAttempts
        }
    }
}
