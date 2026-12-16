import Foundation

/// OpenRouter adapter. OpenRouter serves many vendors' models behind one key and
/// speaks the OpenAI Chat Completions format, so the call is the OpenAI one sent
/// to OpenRouter's endpoint. Stays platform-agnostic (Foundation / URLSession
/// only — no AppKit/UIKit). The model is the one picked on the provider's screen.
struct OpenRouterAdapter: LLMAdapter {
    let apiKey: String
    var model: String = CloudAIBackend.openrouter.defaultModel
    /// Off asks the model not to reason, which most reasoning models on OpenRouter
    /// accept; a model that must reason answers with an error instead.
    var reasoning = false

    var displayName: String { CloudAIBackend.openrouter.displayName }

    private static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    func process(text: String, systemPrompt: String) async throws -> String {
        try await ChatCompletionsClient(
            backend: .openrouter, endpoint: Self.endpoint, model: model, disablesReasoning: !reasoning
        )
            .process(apiKey: apiKey, text: text, systemPrompt: systemPrompt)
    }
}
