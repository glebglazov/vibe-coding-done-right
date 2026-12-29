import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

@Suite("The Dictionary's words about Triggers")
@MainActor
struct SubstitutionCopyTests {

    @Test("Only a model this app offers is named as one that ignores the Spelling")
    func namesOnlyOfferedModels() {
        let withoutGigaAM = SubstitutionCopy.triggersCaption(offeredModels: [.parakeetUltra, .whisperTiny])
        #expect(withoutGigaAM.contains("Parakeet does not use the Spelling"))
        #expect(!withoutGigaAM.contains("GigaAM"))

        let withGigaAM = SubstitutionCopy.triggersCaption(offeredModels: [.parakeetUltra, .gigaAMv4])
        #expect(withGigaAM.contains("GigaAM"))
        #expect(!SubstitutionCopy.triggersCaption(offeredModels: [.whisperTiny]).contains("does not use the Spelling"))
    }
}
