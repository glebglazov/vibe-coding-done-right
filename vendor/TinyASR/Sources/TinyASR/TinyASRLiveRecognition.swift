import CTinyASR
import Foundation

/// Recognizes a recording while it is made, in one language. Text settles
/// sentence by sentence, and what follows the settled text can still change.
/// Not for use from two threads at once.
public final class TinyASRLiveRecognition {
    private let handle: OpaquePointer
    /// Holds the model while this recognizes with it.
    private let model: TinyASRModel
    private let skippedSpeech: SkippedSpeech

    private var settled: [TinyASRWord] = []
    private var volatile: [TinyASRWord] = []

    /// The audio after the last settled word, which is where a hole can still
    /// be found, and how many samples came before it.
    private var samples: [Float] = []
    private var samplesDropped = 0

    /// `language` is a code TinyASR's model has, such as "ru". `context` is the
    /// text whose rare words the recognizer should prefer, or empty.
    public init(model: TinyASRModel, language: String, context: String) throws {
        self.model = model
        skippedSpeech = SkippedSpeech(model: model, language: language, context: context)
        // Low CPU mode decodes in full only where a sentence ends, so a phone
        // stays cool. Beam 0 is TinyASR's default width there.
        let isLowCPU: Int32 = 1
        handle = try reportingErrors { tinyasr_session_new(model.handle, language, nil, 0, isLowCPU, $0, $1) }
        if !context.isEmpty {
            tinyasr_session_set_context(handle, context, nil, nil, 0)
        }
    }

    deinit {
        tinyasr_session_free(handle)
    }

    /// The whole text so far, the part that can still change included.
    public var text: String { (settled + volatile).text }

    /// Hears the next samples and answers whether `text` changed. Blocks while
    /// it recognizes.
    public func push(_ next: [Float]) throws -> Bool {
        samples += next
        return try absorb(tinyasr_session_push(handle, next, next.count))
    }

    /// Settles all that was heard and gives the final text.
    public func finish() throws -> String {
        _ = try absorb(tinyasr_session_finish(handle))
        settled += volatile
        volatile = []

        let end = Self.seconds(samplesDropped + samples.count)
        // A recording with no text so far gets a second pass however short it
        // is: it may hold one short word.
        settled += settled.isEmpty
            ? try skippedSpeech.recognized(from: 0, to: end, in: samples[...], offset: 0)
            : try skippedSpeech.filled([], from: reached, to: end, in: samples[...], offset: offset)
        return settled.text
    }

    private var reached: Double { settled.last?.end ?? 0 }
    private var offset: Double { Self.seconds(samplesDropped) }

    private static func seconds(_ sampleCount: Int) -> Double {
        Double(sampleCount) / Double(TinyASRModel.sampleRate)
    }

    private func absorb(_ json: UnsafePointer<CChar>?) throws -> Bool {
        guard let json else { return false }
        let events = try JSONDecoder().decode([Event].self, from: Data(String(cString: json).utf8))
        for event in events {
            switch event.type {
            case "commit":
                settled += try skippedSpeech.filled(
                    event.words ?? [], from: reached, to: nil, in: samples[...], offset: offset
                )
                forgetSettledAudio()
            case "partial":
                volatile = (event.open ?? []) + (event.tail ?? [])
            default:
                break
            }
        }
        return events.contains { ["commit", "partial"].contains($0.type) }
    }

    private func forgetSettledAudio() {
        let count = min(max(0, Int(reached * Double(TinyASRModel.sampleRate)) - samplesDropped), samples.count)
        samples.removeFirst(count)
        samplesDropped += count
    }

    /// One thing TinyASR says happened. "commit" brings words that are final,
    /// and "partial" replaces the words that are not.
    private struct Event: Decodable {
        let type: String
        let words: [TinyASRWord]?
        let open: [TinyASRWord]?
        let tail: [TinyASRWord]?
    }
}
