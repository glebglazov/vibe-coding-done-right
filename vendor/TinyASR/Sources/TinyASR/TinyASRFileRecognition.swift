import Foundation

/// Recognizes one finished recording, in one language. It hands the text out in
/// pieces, so a caller can stop between two of them. Not for use from two
/// threads at once.
public final class TinyASRFileRecognition {
    private let samples: [Float]
    private let decoding: FileDecoding
    private let skippedSpeech: SkippedSpeech
    /// How far into the recording the text so far answers for.
    private var reached = 0.0
    private var isFinished = false

    /// `language` is a code TinyASR's model has, such as "ru". `context` is the
    /// text whose rare words the recognizer should prefer, or empty.
    public init(model: TinyASRModel, samples: [Float], language: String, context: String) throws {
        self.samples = samples
        decoding = try FileDecoding(model: model, language: language, context: context)
        skippedSpeech = SkippedSpeech(model: model, language: language, context: context)
        decoding.push(samples[...])
        decoding.finish()
    }

    /// The next piece of text, or nil at the end. Blocks while it recognizes.
    public func next() throws -> String? {
        guard !isFinished else { return nil }
        guard let piece = try decoding.next() else {
            isFinished = true
            let words = try remainingWords()
            return words.isEmpty ? nil : words.text
        }
        let words = try skippedSpeech.filled(piece, from: reached, to: nil, in: samples[...], offset: 0)
        reached = max(reached, words.last?.end ?? 0)
        return words.text
    }

    /// What the last piece left out. A recording with no text so far gets a
    /// second pass however short it is: it may hold one short word.
    private func remainingWords() throws -> [TinyASRWord] {
        let end = Double(samples.count) / Double(TinyASRModel.sampleRate)
        guard reached > 0 else {
            return try skippedSpeech.recognized(from: 0, to: end, in: samples[...], offset: 0)
        }
        return try skippedSpeech.filled([], from: reached, to: end, in: samples[...], offset: 0)
    }
}
