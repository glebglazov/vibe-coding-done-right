import Foundation

/// The streamed response of a cloud backend, which all of them send as
/// server-sent events. Each adapter builds its request and reads its own
/// event payloads; this type sends the request, maps an error status, yields
/// the text parts and checks at the end that the backend said it finished.
enum CloudResponseStream {
    /// The output-token limit of every cloud request. A ceiling only: the
    /// backend charges for the tokens it writes, not for the limit. It holds
    /// at least 26000 characters of Russian, four times the longest dictation in
    /// History; a response that still reaches it is an error, not a success.
    static let maxOutputTokens = 8192

    /// What one event payload says.
    enum Event: Equatable {
        case text(String)
        case finished(StopReason)
    }

    /// Why the backend stopped writing.
    enum StopReason: Equatable {
        /// The response is complete.
        case complete
        /// The response reached `maxOutputTokens` and is cut.
        case outputLimit
        /// The backend stopped for another reason, such as a safety filter.
        case other(String)
    }

    private static let dataPrefix = "data:"

    /// Sends `request` and streams the text of the response. `parse` reads one
    /// event payload (the text after `data:`) and returns what it says.
    static func run(
        _ request: URLRequest,
        backend: CloudAIBackend,
        parse: @escaping @Sendable (String) throws -> [Event]
    ) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await read(request, backend: backend, parse: parse) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func read(
        _ request: URLRequest,
        backend: CloudAIBackend,
        parse: (String) throws -> [Event],
        yield: (String) -> Void
    ) async throws {
        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard statusCode == 200 else {
            var body = Data()
            for try await byte in bytes { body.append(byte) }
            throw CloudAIClientError.apiError(
                provider: backend,
                statusCode: statusCode,
                message: CloudAIClientError.apiMessage(in: body)
            )
        }

        var stopReason: StopReason?
        for try await line in bytes.lines {
            guard line.hasPrefix(dataPrefix) else { continue }
            let payload = line.dropFirst(dataPrefix.count).trimmingCharacters(in: .whitespaces)
            if let message = apiErrorMessage(in: payload) {
                throw CloudAIClientError.apiError(provider: backend, statusCode: statusCode, message: message)
            }
            for event in try parse(payload) {
                switch event {
                case .text(let part): if !part.isEmpty { yield(part) }
                case .finished(let reason): stopReason = reason
                }
            }
        }

        switch stopReason {
        case .complete: return
        case .outputLimit: throw CloudAIClientError.outputLimitReached(provider: backend)
        case .other(let reason): throw CloudAIClientError.stoppedEarly(provider: backend, reason: reason)
        case nil: throw CloudAIClientError.invalidResponse(provider: backend)
        }
    }

    /// A backend can report a failure inside a stream that started with 200.
    private static func apiErrorMessage(in payload: String) -> String? {
        guard let json = jsonObject(payload), json["error"] != nil else { return nil }
        return CloudAIClientError.apiMessage(in: Data(payload.utf8))
    }

    /// The payload as a JSON object, or nil for a marker such as `[DONE]`.
    static func jsonObject(_ payload: String) -> [String: Any]? {
        try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any]
    }
}
