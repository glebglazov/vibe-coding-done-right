import FluidAudio
import Foundation
import OSLog
import SherpaOnnx

/// GigaAM-v4, Russian and English, on the CPU through sherpa-onnx
/// (`docs/adr/0032`).
actor GigaAMProvider: TranscriptionProvider {
    let model = TranscriptionModel.gigaAMv4

    // MARK: - Constants
    private nonisolated static let sampleRate = 16_000
    /// The model takes at most 30 seconds in one call. The margin keeps a
    /// stretch clear of that limit.
    private nonisolated static let segmenter = QuietPointSegmenter(
        maximumSampleCount: 28 * sampleRate,
        searchSampleCount: 15 * sampleRate,
        pauseSampleCount: sampleRate * 3 / 10
    )
    /// sherpa-onnx ends the process on audio too short for one encoder frame
    /// (about 25 ms), so anything under a second is padded with silence.
    nonisolated static let minimumSampleCount = sampleRate
    /// Past four threads the decode gains little and takes cores from the app
    /// being dictated into.
    private nonisolated static let threadCount = 4

    private nonisolated static let encoder = "encoder.int8.onnx"
    private nonisolated static let decoder = "decoder.onnx"
    private nonisolated static let joiner = "joiner.onnx"
    private nonisolated static let tokens = "tokens.txt"
    /// The int8 build that sherpa-onnx's author publishes, pinned to one
    /// revision so the hashes stay true. The licence travels with the weights.
    private nonisolated static let publishedFiles = [
        PublishedModelFile(
            name: encoder, byteCount: 240_077_125,
            sha256: "fb46dc31e87e4984dae9a2505dceb2cb9bf7b45dc12992dd09425dc0a773ce9d"
        ),
        PublishedModelFile(
            name: decoder, byteCount: 4_600_143,
            sha256: "af4b2b18119edd8886f7f1707e425fdf6d33b04fecee10694946c097b75073d2"
        ),
        PublishedModelFile(
            name: joiner, byteCount: 2_712_927,
            sha256: "5dd00da87105cefba92ee239a04d6e1fdb8b22c3e8240223aa435da732828aee"
        ),
        PublishedModelFile(
            name: tokens, byteCount: 9_982,
            sha256: "4af4f59269ff664ea6a55838b12fa0cb5e07bd5e019202b4d38b3fbc9275e923"
        ),
        PublishedModelFile(
            name: "LICENSE", byteCount: 1_061,
            sha256: "d02ed0afc408cb4ed5eb34b233096ad8c3db8b6751cd9385276a6725dbf92925"
        )
    ]
    private nonisolated static let source = URL(string: """
        https://huggingface.co/csukuangfj/sherpa-onnx-nemo-transducer-punct-giga-am-v4-ru-en-2026-11-28\
        /resolve/963201ca6ea635f0c37efa8b1d1ab62f9b47cdb1
        """)!

    /// The queue every provider shares, so this model's preparation waits for
    /// another model's rather than competing with it.
    private let preparationQueue: ModelPreparationQueue
    private let modelRoot: URL

    init(preparationQueue: ModelPreparationQueue, modelRoot: URL = TranscriptionModelRoot.url) {
        self.preparationQueue = preparationQueue
        self.modelRoot = modelRoot
    }

    nonisolated var installedDirectory: URL {
        TranscriptionModelRoot.directory(named: model.rawValue, in: modelRoot)
    }

    private nonisolated var download: ModelFileDownload {
        ModelFileDownload(files: Self.publishedFiles, source: Self.source, directory: installedDirectory)
    }

    nonisolated var isInstalled: Bool { download.isComplete }

    private(set) var downloadProgress: Double?

    /// One CPU build runs on every Mac this app runs on.
    func isInstallableOnThisDevice() async throws -> Bool { true }

    private var recognizer: TransducerRecognizer?
    private(set) var isReady = false
    private(set) var initPhase: ModelPreparationPhase = .preparing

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
            // sherpa-onnx can end the process on a damaged file, so the files
            // are checked before each load.
            try await download.discardDamagedFiles()
            if !isInstalled {
                initPhase = .downloadingModel
                defer { downloadProgress = nil }
                try await download.run { [weak self] fraction in
                    Task { await self?.report(downloaded: fraction) }
                }
                Logger.transcription.info("GigaAM download completed in \(start.duration(to: .now))")
            }

            initPhase = .loadingModel
            let directory = installedDirectory
            recognizer = try await withThrowingBlockingTask(qos: .init(Task.currentPriority)) {
                try Self.loadRecognizer(from: directory)
            }
            isReady = true
            initPhase = .ready
            Logger.transcription.info("GigaAM ready (total: \(start.duration(to: .now)))")
        } catch {
            let failure = PreparationFailure(error: error)
            initPhase = .failed(failure)
            Logger.transcription.error("Failed to initialize GigaAM: \(error)")
            throw TranscriptionError.initializationFailed(failure)
        }
    }

    /// Hops the download's progress onto this actor, where the Library polls it
    /// from. A report that arrives after the download ended is dropped.
    private func report(downloaded fraction: Double) {
        guard case .downloadingModel = initPhase else { return }
        downloadProgress = fraction
    }

    private nonisolated static func loadRecognizer(from directory: URL) throws -> TransducerRecognizer {
        let files = TransducerFiles(
            encoder: directory.appending(path: encoder),
            decoder: directory.appending(path: decoder),
            joiner: directory.appending(path: joiner),
            tokens: directory.appending(path: tokens)
        )
        guard let recognizer = TransducerRecognizer(files: files, threadCount: threadCount) else {
            throw TranscriptionError.providerUnavailable
        }
        return recognizer
    }

    /// `settings` and `spellingHints` are unread: GigaAM declares no
    /// Capability (`docs/adr/0019`).
    func transcribe(
        audioFileURL: URL,
        settings: TranscriptionModelSettings,
        spellingHints: SpellingHints
    ) async throws -> String {
        guard let recognizer else {
            throw TranscriptionError.providerUnavailable
        }

        Logger.transcription.info("Transcribing audio file: \(audioFileURL.lastPathComponent)")

        return try await loggingTranscriptionTiming(audioFileURL: audioFileURL) {
            do {
                var texts: [String] = []
                for stretch in try await Self.stretches(of: audioFileURL) {
                    try Task.checkCancellation()
                    texts.append(try await Self.text(of: stretch, with: recognizer))
                }
                return texts.filter { !$0.isEmpty }.joined(separator: " ")
            } catch let cancellation as CancellationError {
                throw cancellation
            } catch {
                throw TranscriptionError.transcriptionFailed(error.localizedDescription)
            }
        }
    }

    /// The recording as pieces the model can take. Reads and resamples the
    /// whole file, which blocks for longer the longer the recording is.
    private nonisolated static func stretches(of audioFileURL: URL) async throws -> [[Float]] {
        try await withThrowingBlockingTask(qos: .userInitiated) {
            let samples = try padded(AudioConverter().resampleAudioFile(audioFileURL))
            return segmenter.segments(of: samples).map { Array(samples[$0]) }
        }
    }

    nonisolated static func padded(_ samples: [Float]) -> [Float] {
        samples + Array(repeating: 0, count: max(0, minimumSampleCount - samples.count))
    }

    private nonisolated static func text(of samples: [Float], with recognizer: TransducerRecognizer) async throws -> String {
        try await withThrowingBlockingTask(qos: .userInitiated) {
            guard let text = recognizer.text(of: samples, sampleRate: sampleRate) else {
                throw TranscriptionError.providerUnavailable
            }
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}
