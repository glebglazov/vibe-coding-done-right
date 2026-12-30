import Foundation

/// A kind of thing a Transcription Model Family can be told. Typed by kind
/// rather than as a list of string options, because two families differ in
/// *what* they accept and not only in the values: Parakeet has no language
/// token and no text prompt at all, which no value of a closed string list can
/// express (`docs/adr/0017`).
enum TranscriptionModelCapability: String, Codable, Sendable, Hashable {
    case languageHint
    case freeTextPrompt
    /// The Dictionary's Spelling Hints. Unlike the other kinds it is not a
    /// setting: one Dictionary serves every family and every Mode, so there is
    /// nothing to type here and nothing a Mode can override (`docs/adr/0025`).
    case spellingHints
}

/// What a Transcription Model Family declares it can be told — or, for a family
/// that accepts nothing, why. The two travel as one answer so a screen built
/// from the declaration can never render no controls and no explanation.
enum TranscriptionModelCapabilities: Equatable, Sendable {
    /// The kinds this family accepts, in the order its settings screen renders
    /// them.
    case kinds([TranscriptionModelCapability])
    /// This family accepts nothing, and this is what its screen says instead.
    case nothing(because: String)
}

extension TranscriptionModelFamily {
    /// What this family accepts, declared once for every member: a family whose
    /// members disagree about a Capability is two families. A settings screen is
    /// built from this, so a new family with an unfamiliar hint means a new
    /// Capability kind rather than a wider string list.
    var capabilities: TranscriptionModelCapabilities {
        switch self {
        case .parakeet:
            .nothing(because: """
                Parakeet accepts no settings. One vocabulary spans Latin and \
                Cyrillic and the language of each word is decided as it is \
                emitted, so there is no language to set — and the model takes \
                no text prompt. It does not use your Dictionary yet.
                """)
        case .whisper:
            .kinds([.languageHint, .freeTextPrompt, .spellingHints])
        case .gigaAM:
            .nothing(because: """
                GigaAM accepts no settings. It knows Russian and English only, \
                tells them apart by itself, and takes no text prompt. In \
                Russian speech it can leave out English words. It does not use \
                your Dictionary yet.
                """)
        case .tinyASR:
            .kinds([.languageHint, .spellingHints])
        }
    }

    /// The Language Hints this family takes, in the order its picker shows
    /// them. Empty for a family that takes none.
    var languageHints: [LanguageHint] {
        switch self {
        case .parakeet, .gigaAM: []
        case .whisper: LanguageHint.allCases
        case .tinyASR: [.detect, .english, .russian, .ukrainian]
        }
    }

    /// What choosing a language commits the user to, said where the choice is
    /// made: the failure it causes is wrong text with no error, which nothing
    /// downstream can flag.
    var languageHintExplanation: String {
        switch self {
        case .parakeet, .gigaAM: ""
        case .whisper: """
            Detect sends no language and lets the model decide. Choosing one \
            forces it, and speech in another language is then translated into \
            it rather than transcribed — with no error.
            """
        case .tinyASR: """
            Detect listens to the recording and picks Russian or English for \
            all of it. For Ukrainian, choose it here. Speech in another \
            language than the one in force comes out as wrong words, with no \
            error.
            """
        }
    }

    /// What becomes of the Dictionary's Spelling Hints.
    var spellingHintsExplanation: String {
        switch self {
        case .parakeet, .gigaAM: ""
        case .whisper: """
            Every entry in your Dictionary is passed to the model as a \
            spelling to prefer. It shares the Vocabulary Prompt's room, and it \
            is a hint the model may ignore.
            """
        case .tinyASR: """
            Your Dictionary is passed to the model as spellings to prefer. It \
            keeps at most 32 words or pairs of words, the rarest ones, and \
            ignores numbers and very short words. It is a hint the model may \
            ignore.
            """
        }
    }

    var takesSpellingHints: Bool {
        guard case .kinds(let kinds) = capabilities else { return false }
        return kinds.contains(.spellingHints)
    }

    /// How many Spelling Hints this family cannot take next to the typed
    /// prompt — what a settings screen owes the user. A family that takes
    /// none leaves out every one. TinyASR is handed all of them and does not
    /// say which it ignored, so its explanation names its limits instead.
    func spellingHintsLeftOut(typed: String, hints: SpellingHints) -> Int {
        switch self {
        case .parakeet, .gigaAM: hints.spellings.count
        case .whisper: WhisperPrompt(typed: typed, hints: hints).hintsLeftOut
        case .tinyASR: 0
        }
    }
}
