import FluidAudio
import Foundation
import OSLog
import TinyASR

/// TinyASR, for English, Russian and Ukrainian, on the CPU (`docs/adr/0033`).
actor TinyASRProvider: TranscriptionProvider {
    let model = TranscriptionModel.tinyASR

    // MARK: - Constants
    /// Past four threads the decode gains little and takes cores from the app
    /// being dictated into.
    private nonisolated static let threadCount = 4
    /// The language detector uses the first 30 seconds of speech. A minute of
    /// audio leaves room for the pauses in it.
    private nonisolated static let detectionSampleCount = 60 * TinyASRModel.sampleRate

    /// What a load leaves in memory.
    private struct Loaded: Sendable {
        let recognizer: TinyASRModel
        let languageDetector: SpokenLanguageDetector
    }

    /// The queue every provider shares, so this model's preparation waits for
    /// another model's rather than competing with it.
    private let preparationQueue: ModelPreparationQueue
    private nonisolated let files: TinyASRFiles

    init(preparationQueue: ModelPreparationQueue, modelRoot: URL = TranscriptionModelRoot.url) {
        self.preparationQueue = preparationQueue
        files = TinyASRFiles(directory: TranscriptionModelRoot.directory(
            named: TranscriptionModel.tinyASR.rawValue, in: modelRoot
        ))
    }

    nonisolated var installedDirectory: URL { files.directory }

    nonisolated var isInstalled: Bool { files.download.isComplete }

    private(set) var downloadProgress: Double?

    /// One CPU build runs on every Mac this app runs on.
    func isInstallableOnThisDevice() async throws -> Bool { true }

    private var loaded: Loaded?
    private(set) var initPhase: ModelPreparationPhase = .preparing
    var isReady: Bool { loaded != nil }

    /// The attempt currently running. A second caller waits on it rather than
    /// downloading the model twice.
    private var attempt: Task<Void, Error>?

    func initialize(urgency: PreparationUrgency) async throws {
        guard !isReady else { return }
        if let attempt {
            return try await attempt.value
        }
        let attempt = Task { try await self.prepareInTurn(urgency: urgency) }
        self.attempt = attempt
        let result = await attempt.result
        self.attempt = nil
        try result.get()
    }

    private func prepareInTurn(urgency: PreparationUrgency) async throws {
        try await preparationQueue.takingTurn(
            urgency: urgency,
            whileHeldBack: { await self.reportHeldBack() }
        ) {
            try await self.prepare()
        }
    }

    private func reportHeldBack() {
        initPhase = .waitingItsTurn
    }

    private func prepare() async throws {
        initPhase = .preparing
        let start = ContinuousClock.now
        do {
            try await files.download.discardDamagedFiles()
            if !isInstalled {
                initPhase = .downloadingModel
                defer { downloadProgress = nil }
                try await files.download.run { [weak self] fraction in
                    Task { await self?.report(downloaded: fraction) }
                }
                Logger.transcription.info("TinyASR download completed in \(start.duration(to: .now))")
            }

            initPhase = .loadingModel
            let files = files
            loaded = try await withThrowingBlockingTask(qos: .init(Task.currentPriority)) {
                try Self.load(files)
            }
            initPhase = .ready
            Logger.transcription.info("TinyASR ready (total: \(start.duration(to: .now)))")
        } catch {
            let failure = PreparationFailure(error: error)
            initPhase = .failed(failure)
            Logger.transcription.error("Failed to initialize TinyASR: \(error)")
            throw TranscriptionError.initializationFailed(failure)
        }
    }

    /// Hops the download's progress onto this actor, where the Library polls it
    /// from. A report that arrives after the download ended is dropped.
    private func report(downloaded fraction: Double) {
        guard case .downloadingModel = initPhase else { return }
        downloadProgress = fraction
    }

    private nonisolated static func load(_ files: TinyASRFiles) throws -> Loaded {
        let voiceDetector = try files.unpacked(TinyASRFiles.voiceDetector)
        return Loaded(
            recognizer: try TinyASRModel(
                recognizer: files.unpacked(TinyASRFiles.recognizer),
                voiceDetector: voiceDetector,
                threadCount: threadCount
            ),
            languageDetector: try SpokenLanguageDetector(
                model: files.unpacked(TinyASRFiles.languageDetector),
                voiceDetector: voiceDetector
            )
        )
    }

    func transcribe(
        audioFileURL: URL,
        settings: TranscriptionModelSettings,
        spellingHints: SpellingHints
    ) async throws -> String {
        guard let loaded else {
            throw TranscriptionError.providerUnavailable
        }

        Logger.transcription.info("Transcribing audio file: \(audioFileURL.lastPathComponent)")
        let instructions = await TinyASRInstructions(settings: settings, spellingHints: spellingHints)

        return try await loggingTranscriptionTiming(audioFileURL: audioFileURL) {
            let cancellation = CancellationFlag()
            do {
                return try await withTaskCancellationHandler {
                    try await withThrowingBlockingTask(qos: .userInitiated) {
                        try Self.text(of: audioFileURL, told: instructions, with: loaded, until: cancellation)
                    }
                } onCancel: {
                    cancellation.set()
                }
            } catch let cancellation as CancellationError {
                throw cancellation
            } catch {
                throw TranscriptionError.transcriptionFailed(error.localizedDescription)
            }
        }
    }

    /// Reads the whole recording, settles its language, and recognizes it piece
    /// by piece. Blocks for longer the longer the recording is.
    private nonisolated static func text(
        of audioFileURL: URL,
        told instructions: TinyASRInstructions,
        with loaded: Loaded,
        until cancellation: CancellationFlag
    ) throws -> String {
        let samples = try AudioConverter().resampleAudioFile(audioFileURL)
        let language = instructions.language ?? loaded.languageDetector.language(
            in: Array(samples.prefix(detectionSampleCount)),
            among: TinyASRInstructions.detectedLanguages
        )
        guard let language else { throw TranscriptionError.providerUnavailable }

        let recognition = try TinyASRFileRecognition(
            model: loaded.recognizer, samples: samples, language: language, context: instructions.context
        )
        var pieces: [String] = []
        while let piece = try recognition.next() {
            try cancellation.check()
            pieces.append(piece)
        }
        return pieces.filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Carries a task's cancellation into the blocking work it waits for, which
/// runs outside the task and cannot see it.
private nonisolated final class CancellationFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isSet = false

    func set() { lock.withLock { isSet = true } }

    func check() throws {
        if lock.withLock({ isSet }) { throw CancellationError() }
    }
}
