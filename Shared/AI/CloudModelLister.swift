import Foundation

/// Lists a Cloud AI Backend's models from the backend's own models endpoint,
/// keeping only the ones that can answer a text prompt.
nonisolated struct CloudModelLister: ModelLister {
    let backend: CloudAIBackend

    // MARK: - Constants

    private static let requestTimeout: TimeInterval = 30
    /// The most models Anthropic and Gemini hand back in one page — enough that
    /// a single page holds every model either offers.
    private static let pageSize = "1000"
    /// OpenAI lists every model it serves, chat or not, with nothing that says
    /// which is which, so chat models are picked out by name.
    private static let openAIChatPrefixes = ["gpt-", "chatgpt-", "o1", "o3", "o4"]
    // ponytail: name heuristic; OpenAI's list has no capability field, revisit when it gets one
    private static let openAINonChatMarkers = [
        "audio", "embedding", "image", "moderation", "realtime", "search", "transcribe", "tts"
    ]

    func models(apiKey: String) async throws -> [ModelOption] {
        guard !apiKey.isEmpty else { throw CloudAIClientError.missingAPIKey(provider: backend) }

        let (data, response) = try await URLSession.shared.data(for: request(apiKey: apiKey))
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            throw CloudAIClientError.apiError(
                provider: backend, statusCode: statusCode, message: CloudAIClientError.apiMessage(in: data)
            )
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw CloudAIClientError.invalidResponse(provider: backend)
        }

        return options(in: json)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private func request(apiKey: String) -> URLRequest {
        var request: URLRequest
        switch backend {
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=\(Self.pageSize)")!)
            request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openai:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        case .gemini:
            var components = URLComponents(string: "https://generativelanguage.googleapis.com/v1beta/models")!
            components.queryItems = [
                URLQueryItem(name: "key", value: apiKey),
                URLQueryItem(name: "pageSize", value: Self.pageSize)
            ]
            request = URLRequest(url: components.url!)
        case .openrouter:
            request = URLRequest(url: URL(string: "https://openrouter.ai/api/v1/models")!)
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }
        request.timeoutInterval = Self.requestTimeout
        return request
    }

    private func options(in json: [String: Any]) -> [ModelOption] {
        switch backend {
        case .anthropic:
            return entries(json["data"]).compactMap { option(id: $0["id"], name: $0["display_name"]) }
        case .openai:
            return entries(json["data"]).compactMap { option(id: $0["id"], name: nil) }
                .filter(Self.isOpenAIChatModel)
        case .gemini:
            return entries(json["models"])
                .filter { ($0["supportedGenerationMethods"] as? [String])?.contains("generateContent") == true }
                .compactMap { entry in
                    let name = (entry["name"] as? String).map { $0.replacingOccurrences(of: "models/", with: "") }
                    return option(id: name, name: entry["displayName"])
                }
        case .openrouter:
            return entries(json["data"]).compactMap { option(id: $0["id"], name: $0["name"]) }
        }
    }

    private func entries(_ value: Any?) -> [[String: Any]] {
        value as? [[String: Any]] ?? []
    }

    private func option(id: Any?, name: Any?) -> ModelOption? {
        guard let id = id as? String, !id.isEmpty else { return nil }
        let name = (name as? String).flatMap { $0.isEmpty ? nil : $0 } ?? id
        return ModelOption(id: id, name: name)
    }

    private static func isOpenAIChatModel(_ option: ModelOption) -> Bool {
        openAIChatPrefixes.contains { option.id.hasPrefix($0) }
            && !openAINonChatMarkers.contains { option.id.contains($0) }
    }
}
