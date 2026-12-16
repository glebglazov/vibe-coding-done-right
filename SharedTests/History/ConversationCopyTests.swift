import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// What the copy actions of a history entry give. One source tree compiled
/// into both `vcdr-macTests` and `vcdr-iosTests`.
@Suite("Conversation copy")
struct ConversationCopyTests {

    @Test("an entry with AI output offers what was said beside the output")
    func processedEntryOffersRawText() {
        let conversation = Conversation(
            id: UUID(),
            inputSegments: [InputSegment(text: "first part"), InputSegment(text: "second part")],
            output: "Cleaned up text",
            label: "AI · Messaging",
            lastUpdated: Date()
        )

        #expect(conversation.copyableText == "Cleaned up text")
        #expect(conversation.copyableRawText == "first part\nsecond part")
    }

    @Test("an entry with no AI output offers no second copy")
    func unprocessedEntryOffersNoRawText() {
        let conversation = Conversation(
            id: UUID(),
            inputSegments: [InputSegment(text: "what was said")],
            output: nil,
            label: nil,
            lastUpdated: Date()
        )

        #expect(conversation.copyableText == "what was said")
        #expect(conversation.copyableRawText == nil)
    }
}
