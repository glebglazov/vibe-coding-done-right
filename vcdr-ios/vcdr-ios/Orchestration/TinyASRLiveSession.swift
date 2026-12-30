import AVFoundation
import Foundation
import OSLog
import TinyASR

/// TinyASR's live view: each captured buffer goes to the recognizer, which
/// settles text sentence by sentence. The transcript this session finishes with
/// is that text, so what is delivered is what the person watched settle.
actor TinyASRLiveSession: RecordingStreamingSession {
    private let provider: TinyASRProvider
    private let settings: TranscriptionModelSettings
    private let spellingHints: SpellingHints
    private let audio = CapturedAudioPipeline()
    private let sampler = WhisperRateSampler()

    /// Recognition blocks its thread, so this actor runs on a queue of its own
    /// instead of a thread every other actor shares. The queue also keeps the
    /// calls to one recognizer in line, which it needs.
    private let queue = DispatchSerialQueue(label: "TinyASRLiveSession", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private enum Listening {
        /// The model is not loaded yet.
        case waitingForModel
        /// The language is not known yet. Holds everything heard so far, which
        /// the recognizer hears first once there is one.
        case detectingLanguage(heard: [Float], checkedAt: Int, with: TinyASRProvider.Loaded)
        case recognizing(TinyASRLiveRecognition)
    }

    private var listening = Listening.waitingForModel
    private var context = ""
    /// What stopped the recognition. The buffers after it are not heard, and
    /// the finish reports it rather than delivering half a transcript.
    private var failure: (any Error)?

    private let liveUpdates: AsyncStream<String>
    private let liveUpdatesInlet: AsyncStream<String>.Continuation

    init(provider: TinyASRProvider, settings: TranscriptionModelSettings, spellingHints: SpellingHints) {
        self.provider = provider
        self.settings = settings
        self.spellingHints = spellingHints
        (liveUpdates, liveUpdatesInlet) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    func start() async throws {
        let loaded = try await provider.prepared()
        let instructions = await TinyASRInstructions(settings: settings, spellingHints: spellingHints)
        context = instructions.context
        if let language = instructions.language {
            listening = .recognizing(try recognition(in: language, with: loaded))
        } else {
            listening = .detectingLanguage(heard: [], checkedAt: 0, with: loaded)
        }
        audio.drain { [weak self, sampler] buffer in
            // Resampled out here, before the hop: an `AVAudioPCMBuffer` is not
            // `Sendable` and cannot cross into an actor, and the samples it
            // carries are.
            let samples = sampler.samples(from: buffer)
            await self?.absorb(samples)
        }
    }

    nonisolated func streamAudio(_ buffer: AVAudioPCMBuffer) {
        audio.yield(buffer)
    }

    func cancel() async {
        audio.cancel()
        liveUpdatesInlet.finish()
        audio.logTally(outcome: "cancelled")
    }

    func finish() async throws -> String {
        await audio.finishDraining()
        liveUpdatesInlet.finish()
        audio.logTally(outcome: "finalized")
        if let failure { throw TranscriptionError.transcriptionFailed(failure.localizedDescription) }

        switch listening {
        case .waitingForModel:
            throw TranscriptionError.providerUnavailable
        case .detectingLanguage(let heard, _, let loaded):
            // Too little speech to be sure of. The likelier language is still a
            // better answer than no transcript.
            return try recognize(heard, with: loaded).finish()
        case .recognizing(let recognition):
            return try recognition.finish()
        }
    }

    func liveTranscriptUpdates() async -> AsyncStream<String> {
        liveUpdates
    }

    // MARK: - Recognition

    private func absorb(_ captured: [Float]) {
        guard failure == nil else { return }
        do {
            switch listening {
            case .waitingForModel:
                break
            case .detectingLanguage(let heard, let checkedAt, let loaded):
                try detectLanguage(in: heard + captured, checkedAt: checkedAt, with: loaded)
            case .recognizing(let recognition):
                if try recognition.push(captured) { liveUpdatesInlet.yield(recognition.text) }
            }
        } catch {
            Logger.transcription.error("TinyASR stopped during a recording: \(error)")
            failure = error
        }
    }

    /// Starts the recognition once enough speech was heard to tell its language.
    private func detectLanguage(
        in heard: [Float], checkedAt: Int, with loaded: TinyASRProvider.Loaded
    ) throws {
        guard heard.count - checkedAt >= Self.samplesPerCheck else {
            listening = .detectingLanguage(heard: heard, checkedAt: checkedAt, with: loaded)
            return
        }
        let recent = Array(heard.suffix(Self.detectionSampleCount))
        guard loaded.languageDetector.secondsOfSpeech(in: recent) >= Self.speechNeeded else {
            listening = .detectingLanguage(heard: heard, checkedAt: heard.count, with: loaded)
            return
        }
        let recognition = try recognize(heard, with: loaded)
        listening = .recognizing(recognition)
        liveUpdatesInlet.yield(recognition.text)
    }

    /// Settles the language of `heard` and recognizes it from its start.
    private func recognize(_ heard: [Float], with loaded: TinyASRProvider.Loaded) throws -> TinyASRLiveRecognition {
        guard let language = loaded.languageDetector.language(
            in: Array(heard.suffix(Self.detectionSampleCount)),
            among: TinyASRInstructions.detectedLanguages
        ) else { throw TranscriptionError.providerUnavailable }
        let recognition = try recognition(in: language, with: loaded)
        _ = try recognition.push(heard)
        return recognition
    }

    private func recognition(
        in language: String, with loaded: TinyASRProvider.Loaded
    ) throws -> TinyASRLiveRecognition {
        try TinyASRLiveRecognition(model: loaded.recognizer, language: language, context: context)
    }

    // MARK: - Constants

    /// How much speech tells Russian from English. In our test 3 seconds were
    /// right for all 160 clips, and 2 seconds gave no answer for 16 of 60.
    nonisolated private static let speechNeeded = 3.0
    /// How much new audio earns another look for speech: half a second.
    nonisolated private static let samplesPerCheck = TinyASRModel.sampleRate / 2
    /// The language detector uses 30 seconds at most, so a long silence before
    /// the first word costs no more than that at each look.
    nonisolated private static let detectionSampleCount = 30 * TinyASRModel.sampleRate
}
