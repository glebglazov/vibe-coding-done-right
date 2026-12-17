import Foundation

/// Reads History entries by id without loading a page of the list: what the
/// export of recordings needs to pair each recording with its raw text.
@MainActor
protocol ConversationReading: AnyObject {
    func conversations(withIDs ids: Set<UUID>) async -> [Conversation]
}

extension LocalHistoryStore: ConversationReading {}
