import Foundation

/// OpenRouter adapter. OpenRouter serves many vendors' models behind one key and
/// speaks the OpenAI Chat Completions format, so the call is the OpenAI one sent
/// to OpenRouter's endpoint. Stays platform-agnostic (Foundation / URLSession
/// only — no AppKit/UIKit). The model is the one picked on the provider's screen.
struct OpenRouterAdapter: LLMAdapter {
    let apiKey: String
    var model: String = CloudAIBackend.openrouter.defaultModel

    var displayName: String { CloudAIBackend.openrouter.displayName }

    private static let endpoint = URL(string: "https://openrouter.ai/api/v1/chat/completions")!

    func process(text: String, systemPrompt: String) async throws -> String {
        try await stream(text: text, systemPrompt: systemPrompt).joined()
    }

    func stream(text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error> {
        ChatCompletionsClient(backend: .openrouter, endpoint: Self.endpoint, model: model)
            .stream(apiKey: apiKey, text: text, systemPrompt: systemPrompt)
    }
}
