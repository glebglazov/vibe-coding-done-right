import Foundation
import SherpaOnnxC

/// The four files a transducer model is made of.
public struct TransducerFiles: Sendable {
    public let encoder: URL
    public let decoder: URL
    public let joiner: URL
    public let tokens: URL

    public init(encoder: URL, decoder: URL, joiner: URL, tokens: URL) {
        self.encoder = encoder
        self.decoder = decoder
        self.joiner = joiner
        self.tokens = tokens
    }
}

/// Turns one stretch of 16 kHz mono speech into text with a NeMo-style
/// transducer. Calls the C API itself, because sherpa-onnx's Swift wrapper ends
/// the process when a model does not load, and VCDR has to report that instead.
/// The C library can still end the process by itself: on files that do not
/// belong together, and on audio too short for one frame. The caller keeps both
/// away from it.
///
/// Sendable because the recognizer does not change after it is created: each
/// call decodes on a stream of its own.
public final class TransducerRecognizer: @unchecked Sendable {
    private static let modelType = "nemo_transducer"
    private static let decodingMethod = "greedy_search"
    private static let provider = "cpu"

    private let recognizer: OpaquePointer

    /// Loads the model into memory. Nil when sherpa-onnx refuses the files.
    /// Blocks for as long as the load takes.
    public init?(files: TransducerFiles, threadCount: Int) {
        // The C config borrows these strings, and the recognizer copies them
        // while it is created, so they are freed when init returns.
        var borrowed: [UnsafeMutablePointer<CChar>?] = []
        defer { borrowed.forEach { free($0) } }
        func cString(_ string: String) -> UnsafePointer<CChar>? {
            let copy = strdup(string)
            borrowed.append(copy)
            return UnsafePointer(copy)
        }

        // Every field left at zero takes sherpa-onnx's own default.
        var config = SherpaOnnxOfflineRecognizerConfig()
        config.model_config.transducer.encoder = cString(files.encoder.path)
        config.model_config.transducer.decoder = cString(files.decoder.path)
        config.model_config.transducer.joiner = cString(files.joiner.path)
        config.model_config.tokens = cString(files.tokens.path)
        config.model_config.model_type = cString(Self.modelType)
        config.model_config.num_threads = Int32(threadCount)
        config.model_config.provider = cString(Self.provider)
        config.decoding_method = cString(Self.decodingMethod)

        guard let recognizer = SherpaOnnxCreateOfflineRecognizer(&config) else { return nil }
        self.recognizer = recognizer
    }

    deinit {
        SherpaOnnxDestroyOfflineRecognizer(recognizer)
    }

    /// The text of `samples`, or nil when sherpa-onnx returns no result. Blocks
    /// for as long as the decode takes.
    public func text(of samples: [Float], sampleRate: Int) -> String? {
        guard let stream = SherpaOnnxCreateOfflineStream(recognizer) else { return nil }
        defer { SherpaOnnxDestroyOfflineStream(stream) }
        SherpaOnnxAcceptWaveformOffline(stream, Int32(sampleRate), samples, Int32(samples.count))
        SherpaOnnxDecodeOfflineStream(recognizer, stream)

        guard let result = SherpaOnnxGetOfflineStreamResult(stream) else { return nil }
        defer { SherpaOnnxDestroyOfflineRecognizerResult(result) }
        guard let text = result.pointee.text else { return nil }
        return String(cString: text)
    }
}
