import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// Asserts each shared cloud adapter's constructed request (endpoint, auth,
/// headers, body) for a fixed input, plus success and error decode — all against
/// `StubURLProtocol` so no live network is touched. Request shapes mirror the
/// platform adapter prior art byte-for-byte. Serialized because `StubURLProtocol`
/// holds the captured request / canned response in static state.

private func jsonBody(_ data: Data?) -> [String: Any] {
    guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
        return [:]
    }
    return obj
}

/// A server-sent-events body with one `data:` line for each payload.
private func sse(_ payloads: [String]) -> Data {
    Data(payloads.map { "data: \($0)\n\n" }.joined().utf8)
}

private func anthropicStream(_ parts: [String], stopReason: String = "end_turn") -> Data {
    sse([#"{"type":"message_start","message":{"id":"msg_1"}}"#]
        + parts.map { #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"\#($0)"}}"# }
        + [#"{"type":"message_delta","delta":{"stop_reason":"\#(stopReason)"}}"#, #"{"type":"message_stop"}"#])
}

private func chatStream(_ parts: [String], finishReason: String? = "stop") -> Data {
    sse(parts.map { #"{"choices":[{"delta":{"content":"\#($0)"},"finish_reason":null}]}"# }
        + (finishReason.map { [#"{"choices":[{"delta":{},"finish_reason":"\#($0)"}]}"#] } ?? [])
        + ["[DONE]"])
}

private func geminiStream(_ parts: [String], finishReason: String? = "STOP") -> Data {
    var payloads = parts.map { #"{"candidates":[{"content":{"role":"model","parts":[{"text":"\#($0)"}]}}]}"# }
    if let finishReason {
        payloads.append(#"{"candidates":[{"content":{"role":"model","parts":[]},"finishReason":"\#(finishReason)"}]}"#)
    }
    return sse(payloads)
}

// MARK: - Anthropic

@Suite("AnthropicAdapter request + decode", .serialized)
final class AnthropicAdapterTests {
    init() { URLProtocol.registerClass(StubURLProtocol.self) }
    deinit { URLProtocol.unregisterClass(StubURLProtocol.self) }

    @Test("constructed request matches the prior art for a fixed input")
    func requestShape() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: anthropicStream(["ok"])
        )

        _ = try await AnthropicAdapter(apiKey: "secret-key")
            .process(text: "hello", systemPrompt: "be brief")

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "secret-key")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")

        let body = jsonBody(StubURLProtocol.lastBody)
        #expect(body["model"] as? String == "claude-haiku-4-5-20251001")
        #expect(body["max_tokens"] as? Int == 8192)
        #expect(body["stream"] as? Bool == true)
        #expect(body["system"] as? String == "be brief")
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.first?["role"] as? String == "user")
        #expect(messages.first?["content"] as? String == "hello")
    }

    @Test("decodes a representative success response")
    func successDecode() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: anthropicStream(["processed ", "text"])
        )

        let result = try await AnthropicAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        #expect(result == "processed text")
    }

    @Test("maps an error response to apiError with the API message")
    func errorDecode() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 401,
            data: Data(#"{"error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8)
        )

        await #expect {
            _ = try await AnthropicAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .apiError(provider, statusCode, message) = error as? CloudAIClientError else { return false }
            return provider == .anthropic && statusCode == 401 && message == "invalid x-api-key"
        }
    }

    @Test("a response cut at the output limit throws, so the caller keeps the raw text")
    func outputLimit() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: anthropicStream(["half a sent"], stopReason: "max_tokens"))

        await #expect {
            _ = try await AnthropicAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .outputLimitReached(provider) = error as? CloudAIClientError else { return false }
            return provider == .anthropic
        }
    }

    @Test("an error event inside the stream is an API error")
    func streamedError() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: sse([#"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#])
        )

        await #expect {
            _ = try await AnthropicAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .apiError(provider, _, message) = error as? CloudAIClientError else { return false }
            return provider == .anthropic && message == "Overloaded"
        }
    }
}

// MARK: - OpenAI

@Suite("OpenAIAdapter request + decode", .serialized)
final class OpenAIAdapterTests {
    init() { URLProtocol.registerClass(StubURLProtocol.self) }
    deinit { URLProtocol.unregisterClass(StubURLProtocol.self) }

    @Test("constructed request matches the prior art for a fixed input")
    func requestShape() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: chatStream(["ok"])
        )

        _ = try await OpenAIAdapter(apiKey: "secret-key")
            .process(text: "hello", systemPrompt: "be brief")

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-key")

        let body = jsonBody(StubURLProtocol.lastBody)
        #expect(body["model"] as? String == "gpt-4o-mini")
        #expect(body["max_tokens"] as? Int == 8192)
        #expect(body["stream"] as? Bool == true)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        #expect(messages.first?["role"] as? String == "system")
        #expect(messages.first?["content"] as? String == "be brief")
        #expect(messages.last?["role"] as? String == "user")
        #expect(messages.last?["content"] as? String == "hello")
    }

    @Test("decodes a representative success response")
    func successDecode() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: chatStream(["processed ", "text"])
        )

        let result = try await OpenAIAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        #expect(result == "processed text")
    }

    @Test("maps an error response to apiError with the API message")
    func errorDecode() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 429,
            data: Data(#"{"error":{"message":"rate limit exceeded","type":"rate_limit_error"}}"#.utf8)
        )

        await #expect {
            _ = try await OpenAIAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .apiError(provider, statusCode, message) = error as? CloudAIClientError else { return false }
            return provider == .openai && statusCode == 429 && message == "rate limit exceeded"
        }
    }

    @Test("a response cut at the output limit throws, so the caller keeps the raw text")
    func outputLimit() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: chatStream(["half a sent"], finishReason: "length"))

        await #expect {
            _ = try await OpenAIAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .outputLimitReached(provider) = error as? CloudAIClientError else { return false }
            return provider == .openai
        }
    }

    @Test("a stream that ends with no stop reason is not a success")
    func noStopReason() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: chatStream(["half a sent"], finishReason: nil))

        await #expect {
            _ = try await OpenAIAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .invalidResponse(provider) = error as? CloudAIClientError else { return false }
            return provider == .openai
        }
    }
}

// MARK: - Gemini

@Suite("GeminiAdapter request + decode", .serialized)
final class GeminiAdapterTests {
    init() { URLProtocol.registerClass(StubURLProtocol.self) }
    deinit { URLProtocol.unregisterClass(StubURLProtocol.self) }

    @Test("constructed request matches the prior art for a fixed input")
    func requestShape() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: geminiStream(["ok"])
        )

        _ = try await GeminiAdapter(apiKey: "secret-key")
            .process(text: "hello", systemPrompt: "be brief")

        let request = try #require(StubURLProtocol.lastRequest)
        let url = try #require(request.url)
        let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        #expect(components.scheme == "https")
        #expect(components.host == "generativelanguage.googleapis.com")
        #expect(components.path == "/v1beta/models/gemini-3.1-flash-lite:streamGenerateContent")
        #expect(components.queryItems?.first(where: { $0.name == "alt" })?.value == "sse")
        #expect(components.queryItems?.first(where: { $0.name == "key" })?.value == "secret-key")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")

        let body = jsonBody(StubURLProtocol.lastBody)
        let contents = try #require(body["contents"] as? [[String: Any]])
        #expect(contents.first?["role"] as? String == "user")
        let parts = try #require(contents.first?["parts"] as? [[String: Any]])
        #expect(parts.first?["text"] as? String == "hello")
        let genConfig = try #require(body["generationConfig"] as? [String: Any])
        #expect(genConfig["maxOutputTokens"] as? Int == 8192)
        let systemInstruction = try #require(body["systemInstruction"] as? [String: Any])
        let sysParts = try #require(systemInstruction["parts"] as? [[String: Any]])
        #expect(sysParts.first?["text"] as? String == "be brief")
    }

    @Test("omits systemInstruction when the system prompt is empty")
    func emptySystemPromptOmitsInstruction() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: geminiStream(["ok"])
        )

        _ = try await GeminiAdapter(apiKey: "k").process(text: "hello", systemPrompt: "")

        let body = jsonBody(StubURLProtocol.lastBody)
        #expect(body["systemInstruction"] == nil)
    }

    @Test("decodes a representative success response")
    func successDecode() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: geminiStream(["processed ", "text"])
        )

        let result = try await GeminiAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        #expect(result == "processed text")
    }

    @Test("maps an error response to apiError with the API message")
    func errorDecode() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 400,
            data: Data(#"{"error":{"code":400,"message":"API key not valid","status":"INVALID_ARGUMENT"}}"#.utf8)
        )

        await #expect {
            _ = try await GeminiAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .apiError(provider, statusCode, message) = error as? CloudAIClientError else { return false }
            return provider == .gemini && statusCode == 400 && message == "API key not valid"
        }
    }

    @Test("a response cut at the output limit throws, so the caller keeps the raw text")
    func outputLimit() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: geminiStream(["half a sent"], finishReason: "MAX_TOKENS"))

        await #expect {
            _ = try await GeminiAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .outputLimitReached(provider) = error as? CloudAIClientError else { return false }
            return provider == .gemini
        }
    }

    @Test("a stop for another reason throws and names the reason")
    func stoppedEarly() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: geminiStream(["half"], finishReason: "SAFETY"))

        await #expect {
            _ = try await GeminiAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .stoppedEarly(provider, reason) = error as? CloudAIClientError else { return false }
            return provider == .gemini && reason == "SAFETY"
        }
    }

    @Test("the model's thought parts stay out of the text")
    func thoughtsSkipped() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: sse([
            #"{"candidates":[{"content":{"parts":[{"text":"thinking","thought":true},{"text":"answer"}]},"finishReason":"STOP"}]}"#
        ]))

        let result = try await GeminiAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        #expect(result == "answer")
    }
}

// MARK: - OpenRouter

@Suite("OpenRouterAdapter request + decode", .serialized)
final class OpenRouterAdapterTests {
    init() { URLProtocol.registerClass(StubURLProtocol.self) }
    deinit { URLProtocol.unregisterClass(StubURLProtocol.self) }

    @Test("sends the Chat Completions request to OpenRouter")
    func requestShape() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: chatStream(["ok"])
        )

        _ = try await OpenRouterAdapter(apiKey: "secret-key")
            .process(text: "hello", systemPrompt: "be brief")

        let request = try #require(StubURLProtocol.lastRequest)
        #expect(request.url?.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer secret-key")

        let body = jsonBody(StubURLProtocol.lastBody)
        #expect(body["model"] as? String == "openai/gpt-4o-mini")
        #expect(body["max_tokens"] as? Int == 8192)
        #expect(body["stream"] as? Bool == true)
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.first?["role"] as? String == "system")
        #expect(messages.first?["content"] as? String == "be brief")
        #expect(messages.last?["role"] as? String == "user")
        #expect(messages.last?["content"] as? String == "hello")
    }

    @Test("decodes a representative success response")
    func successDecode() async throws {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 200,
            data: chatStream(["processed ", "text"])
        )

        let result = try await OpenRouterAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        #expect(result == "processed text")
    }

    @Test("reports an error response under OpenRouter, not OpenAI")
    func errorDecode() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(
            statusCode: 402,
            data: Data(#"{"error":{"code":402,"message":"Insufficient credits"}}"#.utf8)
        )

        await #expect {
            _ = try await OpenRouterAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .apiError(provider, statusCode, message) = error as? CloudAIClientError else { return false }
            return provider == .openrouter && statusCode == 402 && message == "Insufficient credits"
        }
    }

    @Test("a response cut at the output limit throws, so the caller keeps the raw text")
    func outputLimit() async {
        StubURLProtocol.reset()
        StubURLProtocol.stub = .init(statusCode: 200, data: chatStream(["half a sent"], finishReason: "length"))

        await #expect {
            _ = try await OpenRouterAdapter(apiKey: "k").process(text: "x", systemPrompt: "y")
        } throws: { error in
            guard case let .outputLimitReached(provider) = error as? CloudAIClientError else { return false }
            return provider == .openrouter
        }
    }
}
