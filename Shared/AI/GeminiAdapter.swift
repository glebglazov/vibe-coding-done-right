import Foundation

/// Google Gemini streamGenerateContent API adapter. Omits `systemInstruction`
/// when the system prompt is empty. Stays platform-agnostic (Foundation /
/// URLSession only — no AppKit/UIKit). The model is the one picked on the
/// provider's screen.
struct GeminiAdapter: LLMAdapter {
    let apiKey: String
    var model: String = CloudAIBackend.gemini.defaultModel

    var displayName: String { CloudAIBackend.gemini.displayName }

    private static let endpoint = "https://generativelanguage.googleapis.com/v1beta/models"
    private static let requestTimeout: TimeInterval = 30

    func process(text: String, systemPrompt: String) async throws -> String {
        try await stream(text: text, systemPrompt: systemPrompt).joined()
    }

    func stream(text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error> {
        do {
            return CloudResponseStream.run(
                try request(text: text, systemPrompt: systemPrompt),
                backend: .gemini,
                parse: Self.parse
            )
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }

    private func request(text: String, systemPrompt: String) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw CloudAIClientError.missingAPIKey(provider: .gemini) }

        // A typed model ID reaches the path as it was typed, so it is encoded
        // rather than trusted to form a valid URL.
        let path = URL(string: Self.endpoint)!.appendingPathComponent("\(model):streamGenerateContent")
        var components = URLComponents(url: path, resolvingAgainstBaseURL: false)
        components?.queryItems = [
            URLQueryItem(name: "alt", value: "sse"),
            URLQueryItem(name: "key", value: apiKey)
        ]
        guard let url = components?.url else { throw CloudAIClientError.invalidResponse(provider: .gemini) }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = Self.requestTimeout

        var body: [String: Any] = [
            "contents": [
                ["role": "user", "parts": [["text": text]]]
            ],
            "generationConfig": [
                "maxOutputTokens": CloudResponseStream.maxOutputTokens
            ]
        ]
        if !systemPrompt.isEmpty {
            body["systemInstruction"] = ["parts": [["text": systemPrompt]]]
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// One chunk: `candidates[0]` has text parts, and the last chunk has a
    /// `finishReason`. Parts marked `thought` are the model's reasoning, not
    /// its answer.
    private static func parse(_ payload: String) -> [CloudResponseStream.Event] {
        guard let json = CloudResponseStream.jsonObject(payload),
              let candidate = (json["candidates"] as? [[String: Any]])?.first else { return [] }

        let parts = (candidate["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
        var events: [CloudResponseStream.Event] = parts.compactMap { part in
            guard part["thought"] as? Bool != true, let text = part["text"] as? String else { return nil }
            return .text(text)
        }
        if let reason = candidate["finishReason"] as? String {
            events.append(.finished(stopReason(reason)))
        }
        return events
    }

    private static func stopReason(_ reason: String) -> CloudResponseStream.StopReason {
        switch reason {
        case "STOP": .complete
        case "MAX_TOKENS": .outputLimit
        default: .other(reason)
        }
    }
}
