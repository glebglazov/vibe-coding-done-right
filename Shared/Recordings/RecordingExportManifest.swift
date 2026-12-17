import Foundation

/// One line of an export's `manifest.jsonl`: a recording and the raw text of
/// its History entry. `evals/recordings/build_manifest.py --export` reads it.
nonisolated struct RecordingExportRow: Equatable, Sendable {
    let id: UUID
    let rawText: String
    let capturedAt: Date
    let duration: Duration
    let isPinned: Bool

    /// The recordings whose History entry is still there, oldest first. A
    /// recording without an entry has no raw text to test a model against.
    static func rows(
        for recordings: some Collection<StoredRecording>,
        conversations: some Collection<Conversation>
    ) -> [RecordingExportRow] {
        let byID = Dictionary(conversations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return recordings
            .sorted { $0.storedAt < $1.storedAt }
            .compactMap { recording in
                byID[recording.id].map {
                    RecordingExportRow(
                        id: recording.id,
                        rawText: $0.inputText,
                        capturedAt: $0.capturedAt,
                        duration: recording.duration,
                        isPinned: recording.isPinned
                    )
                }
            }
    }
}

nonisolated enum RecordingExportManifest {
    static let fileName = "manifest.jsonl"

    /// One JSON object per line: `{"id", "raw_text", "captured_at",
    /// "duration", "pinned"}`, ending in a newline.
    static func jsonl(for rows: [RecordingExportRow]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        var output = Data()
        for row in rows {
            output.append(try encoder.encode(Line(row)))
            output.append(Self.newline)
        }
        return output
    }

    private static let newline = Data("\n".utf8)

    private struct Line: Encodable {
        let id: String
        let rawText: String
        let capturedAt: String
        let duration: Double
        let pinned: Bool

        enum CodingKeys: String, CodingKey {
            case id
            case rawText = "raw_text"
            case capturedAt = "captured_at"
            case duration
            case pinned
        }

        init(_ row: RecordingExportRow) {
            id = row.id.uuidString
            rawText = row.rawText
            capturedAt = row.capturedAt.formatted(.iso8601)
            let parts = row.duration.components
            duration = Double(parts.seconds) + Double(parts.attoseconds) / Self.attosecondsPerSecond
            pinned = row.isPinned
        }

        private static let attosecondsPerSecond = 1e18
    }
}
