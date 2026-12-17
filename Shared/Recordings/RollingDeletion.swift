import Foundation

/// Which recordings rolling deletion removes to bring the store back under
/// its cap: the oldest unpinned ones, while the unpinned count is over the
/// count cap or the total size, pinned recordings included, is over the size
/// cap. Pinned recordings are never chosen.
nonisolated enum RollingDeletion {
    static func victims(in recordings: [StoredRecording], cap: RecordingStoreCap) -> [UUID] {
        var unpinned = recordings.filter { !$0.isPinned }.sorted { $0.storedAt < $1.storedAt }[...]
        var totalBytes = recordings.reduce(0) { $0 + $1.byteCount }
        var victims: [UUID] = []
        while let oldest = unpinned.first, unpinned.count > cap.count || totalBytes > cap.byteLimit {
            victims.append(oldest.id)
            totalBytes -= oldest.byteCount
            unpinned = unpinned.dropFirst()
        }
        return victims
    }
}
