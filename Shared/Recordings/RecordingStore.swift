import Foundation
import Observation

/// The Recording Store: an opt-in, local-only folder of the most recent
/// recordings, one per History entry, kept so new transcription models can be
/// tried on the user's own voice. It never syncs.
///
/// The switch is off by default. Every finished recording that got a History
/// entry is handed to `take(_:for:)` whatever the switch says: the store keeps
/// it when the switch is on and deletes it otherwise.
@MainActor
protocol RecordingStore: AnyObject, Observable {
    /// "Keep recent recordings". Turning it off keeps what is stored.
    var isEnabled: Bool { get set }
    var cap: RecordingStoreCap { get set }
    /// The stored recordings by History entry id.
    var recordings: [UUID: StoredRecording] { get }
    var summary: RecordingStoreSummary { get }
    /// The folder the recordings live in.
    var directory: URL { get }

    /// Returns once what earlier launches stored is read.
    func load() async

    /// Takes a finished recording's file away from its caller: moves it into
    /// the store under `conversationID` and applies rolling deletion when the
    /// switch is on, deletes it otherwise.
    func take(_ audioURL: URL, for conversationID: UUID) async

    /// Exempts a recording from rolling deletion, or makes it a normal one again.
    func setPinned(_ isPinned: Bool, for conversationID: UUID) async

    /// Deletes one recording, pinned or not. Its History entry went away.
    func delete(conversationID: UUID) async

    /// Deletes every recording, pinned ones included.
    func deleteAll() async

    /// Deletes the recordings an earlier launch stored whose History entry is
    /// gone: deleted on another device, by a sync, or never written because
    /// the run failed after its transcript. Pinned ones too.
    func deleteOrphans(keepingEntries entryIDs: Set<UUID>) async
}
