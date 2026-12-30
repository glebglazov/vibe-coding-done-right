import CTinyASR
import Foundation

/// Finds speech that TinyASR jumped over, and recognizes it again by itself.
///
/// TinyASR can skip several seconds of clear speech in the middle of a long
/// piece and go on as if nothing was said. The words around the hole are right,
/// and the same speech alone comes out whole. Every word carries its time, so
/// a hole shows as two neighbouring words with a long time between them. A real
/// pause looks the same, and costs little: TinyASR's voice detector finds no
/// speech in it, and the second pass adds no words.
struct SkippedSpeech {
    /// The longest time between two words that is left alone. Below this, a
    /// pause between two words is common and a skipped word is not.
    static let shortestGap = 1.5
    /// Seconds of silence before a stretch that is recognized by itself.
    /// TinyASR's voice detector needs a moment to settle, and without it one
    /// short word is taken for no speech.
    private static let leadIn = 1.0

    let model: TinyASRModel
    let language: String
    let context: String

    /// `words` with the speech found in each gap put in its place. `samples`
    /// starts `offset` seconds into the recording. `start` and `end` bound the
    /// stretch these words answer for; a nil `end` leaves what follows the last
    /// word to the next call.
    func filled(
        _ words: [TinyASRWord],
        from start: Double,
        to end: Double?,
        in samples: ArraySlice<Float>,
        offset: Double
    ) throws -> [TinyASRWord] {
        var filled: [TinyASRWord] = []
        var reached = start
        for word in words {
            filled += try recognizedGap(from: reached, to: word.start, in: samples, offset: offset)
            filled.append(word)
            reached = max(reached, word.end)
        }
        if let end {
            filled += try recognizedGap(from: reached, to: end, in: samples, offset: offset)
        }
        return filled
    }

    private func recognizedGap(
        from start: Double, to end: Double, in samples: ArraySlice<Float>, offset: Double
    ) throws -> [TinyASRWord] {
        guard end - start >= Self.shortestGap else { return [] }
        return try recognized(from: start, to: end, in: samples, offset: offset)
    }

    /// The words between two times, recognized by themselves.
    func recognized(
        from start: Double, to end: Double, in samples: ArraySlice<Float>, offset: Double
    ) throws -> [TinyASRWord] {
        let rate = Double(TinyASRModel.sampleRate)
        let lower = min(max(samples.startIndex + Int((start - offset) * rate), samples.startIndex), samples.endIndex)
        let upper = min(max(samples.startIndex + Int((end - offset) * rate), lower), samples.endIndex)
        let recognition = try FileDecoding(model: model, language: language, context: context, leadIn: Self.leadIn)
        recognition.push(samples[lower..<upper])
        recognition.finish()
        var words: [TinyASRWord] = []
        while let piece = try recognition.next() {
            words += piece.map { $0.shifted(by: start) }
        }
        return words
    }
}
