import Foundation

/// One streamed call in the OpenAI Chat Completions wire format, which OpenAI
/// and OpenRouter both speak: the request shape and the chunk decode. The
/// adapters that use it say only where to send it, which model to name, and
/// which backend a failure is reported under.
struct ChatCompletionsClient: Sendable {
    let backend: CloudAIBackend
    let endpoint: URL
    let model: String

    // MARK: - Constants

    private static let requestTimeout: TimeInterval = 30

    func stream(apiKey: String, text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error> {
        do {
            return CloudResponseStream.run(
                try request(apiKey: apiKey, text: text, systemPrompt: systemPrompt),
                backend: backend,
                parse: Self.parse
            )
        } catch {
            return AsyncThrowingStream { $0.finish(throwing: error) }
        }
    }

    private func request(apiKey: String, text: String, systemPrompt: String) throws -> URLRequest {
        guard !apiKey.isEmpty else { throw CloudAIClientError.missingAPIKey(provider: backend) }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = Self.requestTimeout

        let body: [String: Any] = [
            "model": model,
            "max_tokens": CloudResponseStream.maxOutputTokens,
            "stream": true,
            "messages": [
                ["role": "system", "content": systemPrompt],
                ["role": "user", "content": text]
            ]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// One chunk: `choices[0].delta.content` is a text part, and the last
    /// chunk has a `finish_reason`. The closing `[DONE]` marker carries neither.
    private static func parse(_ payload: String) -> [CloudResponseStream.Event] {
        guard let json = CloudResponseStream.jsonObject(payload),
              let choice = (json["choices"] as? [[String: Any]])?.first else { return [] }

        var events: [CloudResponseStream.Event] = []
        if let text = (choice["delta"] as? [String: Any])?["content"] as? String {
            events.append(.text(text))
        }
        if let reason = choice["finish_reason"] as? String {
            events.append(.finished(stopReason(reason)))
        }
        return events
    }

    private static func stopReason(_ reason: String) -> CloudResponseStream.StopReason {
        switch reason {
        case "stop": .complete
        case "length": .outputLimit
        default: .other(reason)
        }
    }
}
