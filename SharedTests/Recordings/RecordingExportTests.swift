import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// The export's contract is the file `evals/recordings/build_manifest.py
/// --export` reads: `manifest.jsonl` lines and `<id>.wav` entries.
@Suite("Recording export")
struct RecordingExportTests {

    private let capturedAt = Date(timeIntervalSince1970: 1_800_000_000)

    private func conversation(id: UUID, text: String, output: String? = nil) -> Conversation {
        Conversation(
            id: id,
            inputSegments: [InputSegment(text: text)],
            output: output,
            label: nil,
            capturedAt: capturedAt,
            lastUpdated: capturedAt,
            status: .normal,
            schemaVersion: Conversation.currentSchemaVersion,
            extras: [:]
        )
    }

    private func recording(id: UUID, storedAt: TimeInterval, pinned: Bool = false, url: URL? = nil) -> StoredRecording {
        StoredRecording(
            id: id,
            url: url ?? URL(fileURLWithPath: "/dev/null"),
            byteCount: 100,
            duration: .milliseconds(2_500),
            storedAt: Date(timeIntervalSince1970: storedAt),
            isPinned: pinned
        )
    }

    @Test("a row carries the entry's raw text, not its processed output")
    func rowUsesRawText() {
        let id = UUID()
        let rows = RecordingExportRow.rows(
            for: [recording(id: id, storedAt: 1, pinned: true)],
            conversations: [conversation(id: id, text: "raw words", output: "Polished.")]
        )
        #expect(rows.count == 1)
        #expect(rows.first?.rawText == "raw words")
        #expect(rows.first?.isPinned == true)
        #expect(rows.first?.capturedAt == capturedAt)
    }

    @Test("a recording whose entry is gone is left out, the rest oldest first")
    func rowsSkipOrphansAndSortOldestFirst() {
        let older = UUID(), newer = UUID(), orphan = UUID()
        let rows = RecordingExportRow.rows(
            for: [
                recording(id: newer, storedAt: 20),
                recording(id: orphan, storedAt: 15),
                recording(id: older, storedAt: 10)
            ],
            conversations: [conversation(id: newer, text: "b"), conversation(id: older, text: "a")]
        )
        #expect(rows.map(\.id) == [older, newer])
    }

    @Test("the manifest has one JSON object per line with the keys the eval script reads")
    func manifestLines() throws {
        let id = UUID()
        let row = RecordingExportRow(
            id: id, rawText: "say \"hi\"\nthen / go", capturedAt: capturedAt,
            duration: .milliseconds(2_500), isPinned: true
        )
        let data = try RecordingExportManifest.jsonl(for: [row, row])
        let text = try #require(String(data: data, encoding: .utf8))
        #expect(text.hasSuffix("\n"))
        let lines = text.split(separator: "\n").map(String.init)
        #expect(lines.count == 2)
        let object = try #require(
            JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any]
        )
        #expect(Set(object.keys) == ["id", "raw_text", "captured_at", "duration", "pinned"])
        #expect(object["id"] as? String == id.uuidString)
        #expect(object["raw_text"] as? String == "say \"hi\"\nthen / go")
        #expect(object["duration"] as? Double == 2.5)
        #expect(object["pinned"] as? Bool == true)
        let stamp = try #require(object["captured_at"] as? String)
        #expect(try Date(stamp, strategy: .iso8601) == capturedAt)
    }

    @Test("the archive is a zip of the wav files and the manifest")
    func archiveHoldsWavsAndManifest() throws {
        let id = UUID()
        let wav = FileManager.default.temporaryDirectory.appendingPathComponent("vcdr-export-test-\(UUID().uuidString).wav")
        try Data("RIFF".utf8).write(to: wav)
        defer { try? FileManager.default.removeItem(at: wav) }
        let stored = recording(id: id, storedAt: 1, url: wav)
        let rows = RecordingExportRow.rows(for: [stored], conversations: [conversation(id: id, text: "hello")])

        let archive = try RecordingExporter.makeArchive(rows: rows, recordings: [id: stored])
        defer { try? FileManager.default.removeItem(at: archive.deletingLastPathComponent()) }

        let header = try Data(contentsOf: archive).prefix(2)
        #expect(header == Data("PK".utf8))
        let listing = try String(decoding: Data(contentsOf: archive), as: UTF8.self)
        #expect(listing.contains("\(id.uuidString).wav"))
        #expect(listing.contains(RecordingExportManifest.fileName))
    }

    @Test("nothing to export is an error, not an empty zip")
    func emptyExportThrows() {
        #expect(throws: RecordingExporter.ExportError.self) {
            try RecordingExporter.makeArchive(rows: [], recordings: [:])
        }
    }
}
