import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

@Suite("RollingDeletion")
struct RollingDeletionTests {

    private static let oneMinuteOfAudio: Int64 = 1_920_000

    private func recording(_ age: Int, bytes: Int64 = oneMinuteOfAudio, pinned: Bool = false) -> StoredRecording {
        StoredRecording(
            id: UUID(),
            url: URL(fileURLWithPath: "/dev/null"),
            byteCount: bytes,
            duration: .seconds(60),
            storedAt: Date(timeIntervalSince1970: TimeInterval(age)),
            isPinned: pinned
        )
    }

    @Test("Under both caps, nothing is deleted")
    func underTheCapsNothingGoes() {
        let recordings = (0..<50).map { recording($0) }
        #expect(RollingDeletion.victims(in: recordings, cap: .fifty).isEmpty)
    }

    @Test("Over the count cap, the oldest unpinned recording goes")
    func overTheCountCapTheOldestGoes() {
        let recordings = (0..<51).map { recording($0) }
        #expect(RollingDeletion.victims(in: recordings.shuffled(), cap: .fifty) == [recordings[0].id])
    }

    @Test("Pinned recordings do not count toward the count cap and are never deleted")
    func pinnedRecordingsAreExempt() {
        let pinned = (0..<10).map { recording($0, pinned: true) }
        let unpinned = (10..<61).map { recording($0) }
        let victims = RollingDeletion.victims(in: pinned + unpinned, cap: .fifty)
        #expect(victims == [unpinned[0].id])
    }

    @Test("Over the size cap, the oldest unpinned recordings go until the store fits")
    func overTheSizeCapTheOldestGo() {
        let longDictation: Int64 = 100_000_000
        let recordings = (0..<3).map { recording($0, bytes: longDictation) }
        let victims = RollingDeletion.victims(in: recordings, cap: .fifty) // 250 MB
        #expect(victims == [recordings[0].id])
    }

    @Test("When pinned recordings alone fill the size cap, every unpinned one goes and no pinned one")
    func fullOfPinned() {
        let pinned = recording(0, bytes: 300_000_000, pinned: true)
        let newest = recording(1)
        #expect(RollingDeletion.victims(in: [pinned, newest], cap: .fifty) == [newest.id])
        #expect(RecordingStoreSummary(recordings: [pinned], cap: .fifty).isFullOfPinned)
    }
}
