import CTinyASR
import Foundation

/// Tells which language is spoken, from the audio alone. TinyASR recognizes in
/// one language that it has to be given, and this is where that answer comes
/// from when nobody chose one.
public final class SpokenLanguageDetector: @unchecked Sendable {
    private let handle: OpaquePointer

    /// Loads the detector and the voice detector it listens through, from the
    /// bytes of their unpacked files, which are copied.
    public init(model: Data, voiceDetector: Data) throws {
        let loaded = model.withUnsafeBytes {
            tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        guard let loaded else {
            throw TinyASRError(reason: "The language detector's file is not valid")
        }
        handle = loaded
        let result = voiceDetector.withUnsafeBytes {
            tinylid_set_vad(loaded, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        guard result == 0 else {
            throw TinyASRError(reason: "The voice detector's file is not valid")
        }
    }

    deinit {
        tinylid_free(handle)
    }

    /// How much of `samples` is speech, in seconds.
    public func secondsOfSpeech(in samples: [Float]) -> Double {
        var speech = [Float](repeating: 0, count: samples.count)
        let count = tinylid_speech(handle, samples, samples.count, &speech)
        return Double(max(0, count)) / Double(TinyASRModel.sampleRate)
    }

    /// The likeliest of `candidates`. Listens to the first 30 seconds of speech,
    /// and to all of the audio when it holds too little speech to count as any,
    /// so one short word still gets an answer. Nil only when the detector knows
    /// none of the candidates.
    public func language(in samples: [Float], among candidates: [String]) -> String? {
        detected(in: samples, among: candidates) ?? likeliest(in: samples, among: candidates)
    }

    private func detected(in samples: [Float], among candidates: [String]) -> String? {
        var code = [CChar](repeating: 0, count: 32)
        let found = tinylid_detect(
            handle, samples, samples.count, candidates.joined(separator: ","), &code, code.count, nil
        )
        return found == 1 ? String(cString: code) : nil
    }

    private func likeliest(in samples: [Float], among candidates: [String]) -> String? {
        var probabilities = [Float](repeating: 0, count: Int(tinylid_num_languages(handle)))
        // Padded to 30 seconds, which is how the detector was trained.
        let isPadded: Int32 = 1
        tinylid_predict(
            handle, samples, samples.count, UInt32(TinyASRModel.sampleRate), isPadded, &probabilities
        )
        return probabilities.enumerated()
            .compactMap { index, probability in
                tinylid_language(handle, UInt32(index)).map { (code: String(cString: $0), probability: probability) }
            }
            .filter { candidates.contains($0.code) }
            .max { $0.probability < $1.probability }?.code
    }
}
