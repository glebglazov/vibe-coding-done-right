import Foundation

/// What TinyASR is told about one recording.
nonisolated struct TinyASRInstructions: Equatable, Sendable {
    /// The languages Detect chooses from. Ukrainian is not one of them: with it
    /// in the list, the detector took 13 of 100 Russian clips for Ukrainian (`docs/adr/0033`).
    static let detectedLanguages = [LanguageHint.russian, .english].compactMap(\.languageCode)

    /// The language to recognize in, or nil when it has to be detected.
    let language: String?
    /// The Dictionary's spellings as one text. TinyASR takes its rare words
    /// from it and prefers them.
    let context: String

    @MainActor
    init(settings: TranscriptionModelSettings, spellingHints: SpellingHints) {
        let hint = settings.languageHint
        language = TranscriptionModelFamily.tinyASR.languageHints.contains(hint) ? hint.languageCode : nil
        context = spellingHints.spellings.joined(separator: ", ")
    }
}
