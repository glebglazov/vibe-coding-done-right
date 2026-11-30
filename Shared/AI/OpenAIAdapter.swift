import Foundation

/// OpenAI Chat Completions API adapter. Stays platform-agnostic (Foundation /
/// URLSession only — no AppKit/UIKit). The model is the one picked on the
/// provider's screen.
struct OpenAIAdapter: LLMAdapter {
    let apiKey: String
    var model: String = CloudAIBackend.openai.defaultModel

    var displayName: String { CloudAIBackend.openai.displayName }

    private static let endpoint = URL(string: "https://api.openai.com/v1/chat/completions")!

    func process(text: String, systemPrompt: String) async throws -> String {
        try await ChatCompletionsClient(backend: .openai, endpoint: Self.endpoint, model: model)
            .process(apiKey: apiKey, text: text, systemPrompt: systemPrompt)
    }
}
