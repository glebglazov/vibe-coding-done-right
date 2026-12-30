import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

@Suite("What TinyASR is told, and how its files are read")
@MainActor
struct TinyASRTests {

    @Test("Its Language picker shows Detect and the three languages it knows")
    func languagePicker() {
        #expect(TranscriptionModelFamily.tinyASR.languageHints == [.detect, .english, .russian, .ukrainian])
        #expect(TranscriptionModelFamily.whisper.languageHints == LanguageHint.allCases)
    }

    @Test("Each family that shows a setting explains it")
    func explanations() {
        for family in TranscriptionModelFamily.allCases {
            guard case .kinds(let kinds) = family.capabilities else { continue }
            #expect(kinds.contains(.languageHint) == !family.languageHints.isEmpty)
            #expect(kinds.contains(.languageHint) == !family.languageHintExplanation.isEmpty)
            #expect(kinds.contains(.spellingHints) == !family.spellingHintsExplanation.isEmpty)
        }
    }

    @Test("A chosen language is the one it recognizes in, and Detect leaves it to the recording")
    func language() {
        func language(_ hint: LanguageHint) -> String? {
            TinyASRInstructions(settings: TranscriptionModelSettings(languageHint: hint), spellingHints: .none).language
        }
        #expect(language(.ukrainian) == "uk")
        #expect(language(.russian) == "ru")
        #expect(language(.detect) == nil)
        // A language it does not know would make it refuse the recording.
        #expect(language(.german) == nil)
        #expect(TinyASRInstructions.detectedLanguages == ["ru", "en"])
    }

    @Test("It is told every spelling in the Dictionary")
    func dictionary() {
        let entries = ["New Relic", "Tailscale"].map { Substitution(triggerPhrases: [], replacement: $0, lastUpdated: .now) }
        let context = TinyASRInstructions(settings: .default, spellingHints: SpellingHints(entries)).context
        #expect(context.contains("New Relic"))
        #expect(context.contains("Tailscale"))
        #expect(TinyASRInstructions(settings: .default, spellingHints: .none).context.isEmpty)
    }

    @Test("Its size reads in megabytes, not as zero")
    func size() {
        #expect(TranscriptionModel.tinyASR.approximateSizeOnDisk == 39_000_000)
    }

    /// `printf 'hello hello hello' | gzip -n | base64`, and the same with the
    /// original file name in the header.
    @Test("A packed file is unpacked, with or without a file name in its header", arguments: [
        "H4sIAAAAAAAAA8tIzcnJV8hAkACAiPnlEQAAAA==", "H4sICM9NNGsAA2hlbGxvLnR4dADLSM3JyVfIQJAAgIj55REAAAA="
    ])
    func unpacks(base64: String) throws {
        let packed = try #require(Data(base64Encoded: base64))
        #expect(try GzipData.unpacked(packed) == Data("hello hello hello".utf8))
    }

    @Test("A file that is not packed, or is cut short, is refused")
    func refusesOther() throws {
        #expect(throws: (any Error).self) { try GzipData.unpacked(Data("this is a plain text file".utf8)) }
        #expect(throws: (any Error).self) { try GzipData.unpacked(Data([0x1f, 0x8b, 0x08])) }
    }
}
