import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

nonisolated private func isolatedDefaults() -> UserDefaults {
    UserDefaults(suiteName: "vcdr.test.\(UUID().uuidString)")!
}

private struct FakeModelLister: ModelLister {
    var models: [ModelOption] = []
    var failure: CloudAIClientError?

    func models(apiKey: String) async throws -> [ModelOption] {
        if let failure { throw failure }
        return models
    }
}

// MARK: - Provider Model Choice

@Suite("ProviderModelChoice")
struct ProviderModelChoiceTests {
    @Test("a backend with no pick asks for its default model")
    func defaultsWithoutPick() {
        let choice = ProviderModelChoice(userDefaults: isolatedDefaults())
        for backend in CloudAIBackend.allCases {
            #expect(choice.model(for: backend) == backend.defaultModel)
        }
    }

    @Test("a pick is kept per backend")
    func keepsPickPerBackend() {
        let defaults = isolatedDefaults()
        ProviderModelChoice(userDefaults: defaults).setModel("anthropic/claude-sonnet-4.5", for: .openrouter)

        let reloaded = ProviderModelChoice(userDefaults: defaults)
        #expect(reloaded.model(for: .openrouter) == "anthropic/claude-sonnet-4.5")
        #expect(reloaded.model(for: .openai) == CloudAIBackend.openai.defaultModel)
    }

    @Test("reasoning is off until turned on, per backend")
    func reasoningOffByDefault() {
        let defaults = isolatedDefaults()
        #expect(ProviderModelChoice(userDefaults: defaults).reasoningEnabled(for: .openrouter) == false)

        ProviderModelChoice(userDefaults: defaults).setReasoningEnabled(true, for: .openrouter)

        let reloaded = ProviderModelChoice(userDefaults: defaults)
        #expect(reloaded.reasoningEnabled(for: .openrouter))
        #expect(reloaded.reasoningEnabled(for: .openai) == false)
    }
}

// MARK: - Model Picker

@Suite("ModelPicker search and pick")
@MainActor
struct ModelPickerTests {
    private let listed = [
        ModelOption(id: "anthropic/claude-haiku-4.5", name: "Claude Haiku 4.5"),
        ModelOption(id: "openai/gpt-4o-mini", name: "GPT-4o mini"),
        ModelOption(id: "google/gemini-2.5-flash", name: "Gemini 2.5 Flash")
    ]

    private func loadedPicker(defaults: UserDefaults = isolatedDefaults()) async -> ModelPicker {
        let picker = ModelPicker(
            backend: .openrouter,
            choice: ProviderModelChoice(userDefaults: defaults),
            lister: FakeModelLister(models: listed)
        )
        await picker.load(apiKey: "k")
        return picker
    }

    @Test("search matches the name or the ID, ignoring case")
    func searchMatchesNameOrID() async {
        let picker = await loadedPicker()

        picker.query = "HAIKU"
        #expect(picker.visibleModels.map(\.id) == ["anthropic/claude-haiku-4.5"])

        picker.query = "openai/"
        #expect(picker.visibleModels.map(\.id) == ["openai/gpt-4o-mini"])

        picker.query = "  "
        #expect(picker.visibleModels.count == listed.count)
    }

    @Test("typed text is offered as a model ID unless a listed model has exactly that ID")
    func typedModelID() async {
        let picker = await loadedPicker()

        picker.query = "mistralai/mistral-small"
        #expect(picker.typedModelID == "mistralai/mistral-small")

        picker.query = "openai/gpt-4o-mini"
        #expect(picker.typedModelID == nil)

        picker.query = "two words"
        #expect(picker.typedModelID == nil)
    }

    @Test("a pick is stored for the next AI call")
    func pickIsStored() async {
        let defaults = isolatedDefaults()
        let picker = await loadedPicker(defaults: defaults)

        picker.select("google/gemini-2.5-flash")

        #expect(picker.selectedModel == "google/gemini-2.5-flash")
        #expect(ProviderModelChoice(userDefaults: defaults).model(for: .openrouter) == "google/gemini-2.5-flash")
    }

    @Test("only OpenRouter offers the reasoning switch, and flipping it is stored")
    func reasoningSwitch() {
        let defaults = isolatedDefaults()
        let openRouter = ModelPicker(
            backend: .openrouter, choice: ProviderModelChoice(userDefaults: defaults), lister: FakeModelLister()
        )
        let openAI = ModelPicker(
            backend: .openai, choice: ProviderModelChoice(userDefaults: defaults), lister: FakeModelLister()
        )
        #expect(openRouter.offersReasoningSwitch)
        #expect(openAI.offersReasoningSwitch == false)

        openRouter.reasoningEnabled = true

        #expect(ProviderModelChoice(userDefaults: defaults).reasoningEnabled(for: .openrouter))
    }

    @Test("a failed load shows the backend's message and still takes a typed ID")
    func failedLoad() async {
        let picker = ModelPicker(
            backend: .openai,
            choice: ProviderModelChoice(userDefaults: isolatedDefaults()),
            lister: FakeModelLister(failure: .apiError(provider: .openai, statusCode: 401, message: "Incorrect API key"))
        )
        await picker.load(apiKey: "bad")

        guard case .failed(let message) = picker.phase else {
            Issue.record("expected a failed phase, got \(picker.phase)")
            return
        }
        #expect(message.contains("Incorrect API key"))
        #expect(picker.selectedModel == CloudAIBackend.openai.defaultModel)

        picker.query = "gpt-4.1"
        #expect(picker.typedModelID == "gpt-4.1")
    }
}

// MARK: - Cloud Model Lister

@Suite("CloudModelLister request + decode", .serialized)
final class CloudModelListerTests {
    init() { URLProtocol.registerClass(StubURLProtocol.self) }
    deinit { URLProtocol.unregisterClass(StubURLProtocol.self) }

    private func list(_ backend: CloudAIBackend, answering json: String) async throws -> [ModelOption] {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: Data(json.utf8))
        return try await CloudModelLister(backend: backend).models(apiKey: "secret-key")
    }

    @Test("Anthropic: asks with its key headers and reads display names")
    func anthropic() async throws {
        let models = try await list(.anthropic, answering: #"""
        {"data":[{"id":"claude-sonnet-4-5","display_name":"Claude Sonnet 4.5"},
                 {"id":"claude-haiku-4-5","display_name":"Claude Haiku 4.5"}]}
        """#)

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/models?limit=1000")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret-key")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")
        #expect(models == [
            ModelOption(id: "claude-haiku-4-5", name: "Claude Haiku 4.5"),
            ModelOption(id: "claude-sonnet-4-5", name: "Claude Sonnet 4.5")
        ])
    }

    @Test("OpenAI: keeps only chat models")
    func openAI() async throws {
        let models = try await list(.openai, answering: #"""
        {"data":[{"id":"gpt-4o-mini"},{"id":"text-embedding-3-small"},{"id":"gpt-4o-mini-tts"},
                 {"id":"whisper-1"},{"id":"o3-mini"},{"id":"gpt-4o-realtime-preview"},{"id":"dall-e-3"}]}
        """#)

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/models")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-key")
        #expect(models.map(\.id) == ["gpt-4o-mini", "o3-mini"])
    }

    @Test("Gemini: keeps models that generate content and drops the models/ prefix")
    func gemini() async throws {
        let models = try await list(.gemini, answering: #"""
        {"models":[
          {"name":"models/gemini-2.5-flash","displayName":"Gemini 2.5 Flash","supportedGenerationMethods":["generateContent","countTokens"]},
          {"name":"models/text-embedding-004","displayName":"Text Embedding 004","supportedGenerationMethods":["embedContent"]}
        ]}
        """#)

        let request = try #require(StubURLProtocol.lastRequest)
        let components = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        #expect(components.host == "generativelanguage.googleapis.com")
        #expect(components.path == "/v1beta/models")
        #expect(components.queryItems?.first(where: { $0.name == "key" })?.value == "secret-key")
        #expect(models == [ModelOption(id: "gemini-2.5-flash", name: "Gemini 2.5 Flash")])
    }

    @Test("OpenRouter: reads every listed model with its name")
    func openRouter() async throws {
        let models = try await list(.openrouter, answering: #"""
        {"data":[{"id":"openai/gpt-4o-mini","name":"OpenAI: GPT-4o-mini"},
                 {"id":"anthropic/claude-haiku-4.5","name":"Anthropic: Claude Haiku 4.5"}]}
        """#)

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/models")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-key")
        #expect(models.map(\.id) == ["anthropic/claude-haiku-4.5", "openai/gpt-4o-mini"])
    }

    @Test("an error answer is reported with the backend's message")
    func errorAnswer() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 401, data: Data(#"{"error":{"message":"Incorrect API key"}}"#.utf8))

        await #expect {
            _ = try await CloudModelLister(backend: .openai).models(apiKey: "bad")
        } throws: { error in
            guard case let .apiError(provider, statusCode, message) = error as? CloudAIClientError else { return false }
            return provider == .openai && statusCode == 401 && message == "Incorrect API key"
        }
    }
}

// MARK: - Picked model reaches the request

@Suite("Adapters ask for the picked model", .serialized)
final class PickedModelRequestTests {
    init() { URLProtocol.registerClass(StubURLProtocol.self) }
    deinit { URLProtocol.unregisterClass(StubURLProtocol.self) }

    @Test("Chat Completions adapters put the picked model in the body")
    func chatCompletions() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8))

        _ = try await CloudAIBackend.openrouter
            .makeAdapter(apiKey: "k", model: "anthropic/claude-sonnet-4.5", reasoning: false)
            .process(text: "x", systemPrompt: "y")

        let body = try #require(StubURLProtocol.lastBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        #expect(body["model"] as? String == "anthropic/claude-sonnet-4.5")
    }

    @Test("OpenRouter turns reasoning off unless it is on, and OpenAI never names it")
    func reasoningField() async throws {
        func sentBody(_ backend: CloudAIBackend, reasoning: Bool) async throws -> [String: Any] {
            StubURLProtocol.reset()
            StubURLProtocol.stub = .init(statusCode: 200, data: Data(#"{"choices":[{"message":{"content":"ok"}}]}"#.utf8))
            _ = try await backend.makeAdapter(apiKey: "k", model: "m", reasoning: reasoning)
                .process(text: "x", systemPrompt: "y")
            return try #require(StubURLProtocol.lastBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] })
        }

        let off = try await sentBody(.openrouter, reasoning: false)
        #expect((off["reasoning"] as? [String: Any])?["enabled"] as? Bool == false)

        let on = try await sentBody(.openrouter, reasoning: true)
        #expect(on["reasoning"] == nil)

        let openAI = try await sentBody(.openai, reasoning: false)
        #expect(openAI["reasoning"] == nil)
    }

    @Test("Gemini puts the picked model in the path")
    func gemini() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: Data(#"{"candidates":[{"content":{"parts":[{"text":"ok"}]}}]}"#.utf8)
        )

        _ = try await CloudAIBackend.gemini
            .makeAdapter(apiKey: "k", model: "gemini-2.5-pro", reasoning: false)
            .process(text: "x", systemPrompt: "y")

        let url = try #require(StubURLProtocol.lastRequest?.url)
        #expect(url.path == "/v1beta/models/gemini-2.5-pro:generateContent")
        #expect(url.absoluteString.hasPrefix("https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-pro:generateContent?"))
    }
}
