import Foundation
import OSLog
import TinyASR

/// TinyASR, for English, Russian and Ukrainian, on the CPU (`docs/adr/0033`).
actor TinyASRProvider: StreamingTranscriptionProvider {
    let model = TranscriptionModel.tinyASR

    // MARK: - Constants
    /// The fast cores of an iPhone. A third thread would land on a slow core,
    /// and every step waits for its slowest thread.
    private nonisolated static let threadCount = 2

    /// What a load leaves in memory, and what a live session listens with.
    struct Loaded: Sendable {
        let recognizer: TinyASRModel
        let languageDetector: SpokenLanguageDetector
    }

    private nonisolated let files: TinyASRFiles

    init(modelRoot: URL = TranscriptionModelRoot.url) {
        files = TinyASRFiles(directory: TranscriptionModelRoot.directory(
            named: TranscriptionModel.tinyASR.rawValue, in: modelRoot
        ))
    }

    nonisolated var installedDirectory: URL { files.directory }

    nonisolated var isInstalled: Bool { files.download.isComplete }

    private(set) var downloadProgress: Double?

    /// One CPU build runs on every device this app runs on.
    func isInstallableOnThisDevice() async throws -> Bool { true }

    private var loaded: Loaded?
    private(set) var initPhase: ModelPreparationPhase = .preparing

    /// The attempt currently running. A launch warm and a run's own preparation
    /// race (`docs/adr/0006`), and the second caller waits on the first rather
    /// than downloading the model twice.
    private var attempt: Task<Loaded, Error>?

    /// The loaded model, having prepared it if this is the first ask.
    func prepared() async throws -> Loaded {
        if let loaded { return loaded }
        if let attempt { return try await attempt.value }
        let attempt = Task { try await self.prepare() }
        self.attempt = attempt
        let result = await attempt.result
        self.attempt = nil
        return try result.get()
    }

    func initialize() async throws {
        _ = try await prepared()
    }

    private func prepare() async throws -> Loaded {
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
            let loaded = try await withThrowingBlockingTask(qos: .init(Task.currentPriority)) {
                try Self.load(files)
            }
            self.loaded = loaded
            initPhase = .ready
            Logger.transcription.info("TinyASR ready (total: \(start.duration(to: .now)))")
            return loaded
        } catch {
            let failure = PreparationFailure(error: error)
            initPhase = .failed(failure)
            Logger.transcription.error("Failed to initialize TinyASR: \(error)")
            throw TranscriptionError.initializationFailed(failure.message)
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

    nonisolated func makeLiveSession(
        settings: TranscriptionModelSettings,
        spellingHints: SpellingHints
    ) -> any RecordingStreamingSession {
        TinyASRLiveSession(provider: self, settings: settings, spellingHints: spellingHints)
    }
}
