import Foundation

/// One text-enhancement call: text in, system prompt in, enhanced text out (or
/// throw). This is the `LLM Adapter` of the shared LLM Adapter Seam.
/// Cloud HTTP adapters (Anthropic, OpenAI, Gemini) and the `ProviderCascade`
/// conform to it; platform backends such as Apple AFM conform on their own side
/// and are wired in by platform AI Provider Selection — never registered here.
///
/// Adapters stay platform-agnostic (Foundation / URLSession / OSLog only — no
/// AppKit or UIKit) so the seam compiles into every app and extension target.
/// Sendable + existential-friendly, matching the transcription and history store
/// seams already shared across platforms.
protocol LLMAdapter: Sendable {
    /// Human-readable name for logs / UI.
    var displayName: String { get }
    func process(text: String, systemPrompt: String) async throws -> String
    /// The same call, with the text in parts as the backend writes it. The
    /// stream finishes only when the response is complete, and throws when it
    /// is not, so the parts joined are what `process` returns. The cascade
    /// reads it to tell a slow but live backend from a stalled one.
    func stream(text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error>
}

extension LLMAdapter {
    /// A backend that cannot stream gives its whole text as one part.
    func stream(text: String, systemPrompt: String) -> AsyncThrowingStream<String, Error> {
        singlePartStream { try await process(text: text, systemPrompt: systemPrompt) }
    }
}

/// A stream with the one part that `produce` returns.
func singlePartStream(
    _ produce: @escaping @Sendable () async throws -> String
) -> AsyncThrowingStream<String, Error> {
    AsyncThrowingStream { continuation in
        let task = Task {
            do {
                continuation.yield(try await produce())
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
    }
}

extension AsyncThrowingStream where Element == String {
    /// All parts joined, for a caller that wants the whole text.
    func joined() async throws -> String {
        var text = ""
        for try await part in self { text += part }
        return text
    }
}
