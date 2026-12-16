import Foundation

/// Anthropic Messages API adapter, streamed. Stays platform-agnostic
/// (Foundation / URLSession only — no AppKit/UIKit). The model is the one
/// picked on the provider's screen.
struct AnthropicAdapter: LLMAdapter {
    let apiKey: String
    var model: String = CloudAIBackend.anthropic.defaultModel

    var displayName: String { CloudAIBackend.anthropic.displayName }

    private static let endpoint = "https://api.anthropic.com/v1/messages"
    private static let requestTimeout: TimeInterval = 30

    func process(text: String, systemPrompt: String) async throws -> String {
        try await stream(text: text, systemPrompt: systemPrompt).joined()
    }

    func stream(text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error> {
        do {
            return CloudResponseStream.run(
                try request(text: text, systemPrompt: systemPrompt),
                backend: .anthropic,
                parse: Self.parse
            )
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }

    private func request(text: String, systemPrompt: String) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw CloudAIClientError.missingAPIKey(provider: .anthropic) }

        var request = URLRequest(url: URL(string: Self.endpoint)!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        request.timeoutInterval = Self.requestTimeout

        let body: [String: Any] = [
            "model": model,
            "max_tokens": CloudResponseStream.maxOutputTokens,
            "stream": true,
            "system": systemPrompt,
            "messages": [["role": "user", "content": text]]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// A `content_block_delta` event has a text part, and the
    /// `message_delta` event has the `stop_reason`. Other events carry neither.
    private static func parse(_ payload: String) -> [CloudResponseStream.Event] {
        guard let json = CloudResponseStream.jsonObject(payload),
              let delta = json["delta"] as? [String: Any] else { return [] }

        switch json["type"] as? String {
        case "content_block_delta":
            guard let text = delta["text"] as? String else { return [] }
            return [.text(text)]
        case "message_delta":
            guard let reason = delta["stop_reason"] as? String else { return [] }
            return [.finished(stopReason(reason))]
        default:
            return []
        }
    }

    private static func stopReason(_ reason: String) -> CloudResponseStream.StopReason {
        switch reason {
        case "end_turn", "stop_sequence": .complete
        case "max_tokens": .outputLimit
        default: .other(reason)
        }
    }
}
