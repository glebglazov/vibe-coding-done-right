import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// A drain reads what the Local Store owes, writes those Record Files, and then
/// marks them exported. The user keeps editing while it writes, so the version
/// a drain marks is not always the version the Local Store holds by then, and
/// a second drain can start while the first still writes. Either way the other
/// devices must end up with the newest version.
@MainActor
@Suite("Record File export")
struct RecordFileExportTests {

    // MARK: - Fixtures

    /// Enough segments that encoding them takes far longer than a short
    /// edit's whole drain.
    private static let longSegmentCount = 100_000
    /// How long the long version gets to land over the edit. Several times
    /// what encoding it takes.
    private static let regressionWindowMS = 4000

    private func makeTempRoot() -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr-export-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func eventually(
        timeoutMS: Int = 5000,
        stepMS: Int = 20,
        _ condition: @MainActor () -> Bool
    ) async -> Bool {
        let steps = max(1, timeoutMS / stepMS)
        for _ in 0..<steps {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(stepMS))
        }
        return condition()
    }

    private func conversation(
        _ id: UUID,
        output: String,
        segments: Int = 0,
        at lastUpdated: Date
    ) -> Conversation {
        Conversation(
            id: id,
            inputSegments: (0..<segments).map { _ in InputSegment(text: "word") },
            output: output,
            label: nil,
            lastUpdated: lastUpdated
        )
    }

    /// Every conversation's output as its Record File holds it.
    private func recordFileOutputs(in directory: URL) -> [UUID: String] {
        let decoder = HistoryJSONCoders.makeDecoder()
        var outputs: [UUID: String] = [:]
        for entry in ConversationFileArchive(directory: directory).liveEntries() {
            let conversation = ConversationFileArchive.readConversation(at: entry.url, decoder: decoder)
            outputs[entry.id] = conversation?.output
        }
        return outputs
    }

    // MARK: - Conversations

    @Test("A conversation edited while a drain writes its older version still owes its Record File")
    func editDuringDrainStaysOwed() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ConversationDatabase(fileURL: root.appendingPathComponent("history.sqlite3"))
        let directory = root.appendingPathComponent("conversations", isDirectory: true)
        let archive = ConversationFileArchive(directory: directory)
        archive.ensureDirectoryExists()

        let id = UUID()
        let start = Date()
        let filename = ConversationFileArchive.snapshotFilename(id: id, createdAt: start)
        database.save(conversation(id, output: "first", at: start), filename: filename)

        // A drain reads the first version; the user edits before it marks it.
        let inFlight = database.pendingExports()
        database.save(conversation(id, output: "edited", at: start.addingTimeInterval(1)), filename: filename)
        inFlight.forEach(database.markExported)

        #expect(database.pendingExports().count == 1, "the edit still owes its Record File")
        HistoryExporter.drain(database, to: archive)
        #expect(recordFileOutputs(in: directory) == [id: "edited"])
        #expect(database.pendingExports().isEmpty)
    }

    @Test("A newer delete made while a drain writes an older delete still owes its Record File")
    func newerDeleteDuringDrainStaysOwed() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try ConversationDatabase(fileURL: root.appendingPathComponent("history.sqlite3"))

        let id = UUID()
        let start = Date()
        database.delete(id: id, deletedAt: start)
        let inFlight = database.pendingExports()
        // Another device brought the conversation back, and the user deleted it again.
        database.delete(id: id, deletedAt: start.addingTimeInterval(1))
        inFlight.forEach(database.markExported)

        let owed = database.pendingExports().compactMap { export -> Date? in
            guard case .tombstone(_, let deletedAt) = export else { return nil }
            return deletedAt
        }
        #expect(owed == [start.addingTimeInterval(1)])
    }

    @Test("An edit made while a drain writes a long conversation reaches the Record File after it")
    func editDuringLongDrainLandsLast() async throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let databaseURL = root.appendingPathComponent("history.sqlite3")
        let directory = root.appendingPathComponent("conversations", isDirectory: true)
        let store = LocalHistoryStore(snapshot: try LocalHistoryStore.loadSnapshot(fileURL: databaseURL))
        await store.syncRecordFiles(in: directory)

        // A second build sharing the Local Store makes the edits, so neither
        // starts a drain and the store never decodes the long version itself.
        let otherBuild = try ConversationDatabase(fileURL: databaseURL)
        let marker = UUID()
        let long = UUID()
        let start = Date()
        let longFilename = ConversationFileArchive.snapshotFilename(id: long, createdAt: start)
        otherBuild.save(
            conversation(marker, output: "marker", at: start),
            filename: ConversationFileArchive.snapshotFilename(id: marker, createdAt: start)
        )
        otherBuild.save(
            conversation(long, output: "long", segments: Self.longSegmentCount, at: start),
            filename: longFilename
        )

        // This drain writes the marker first and then spends a while on the
        // long version, so the marker's file says it is on the long one now.
        store.record(conversationID: UUID(), inputSegments: [], output: "first drain", label: nil)
        #expect(await eventually(stepMS: 1) { recordFileOutputs(in: directory)[marker] != nil })
        otherBuild.save(conversation(long, output: "short", at: start.addingTimeInterval(1)), filename: longFilename)
        store.record(conversationID: UUID(), inputSegments: [], output: "second drain", label: nil)

        #expect(await eventually { recordFileOutputs(in: directory)[long] == "short" })
        let regressed = await eventually(timeoutMS: Self.regressionWindowMS) {
            recordFileOutputs(in: directory)[long] == "long"
        }
        #expect(!regressed, "the first drain wrote the long version over the edit")
    }

    // MARK: - Substitutions

    @Test("A Substitution edited while a drain writes its older version still owes its Record File")
    func substitutionEditDuringDrainStaysOwed() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try SubstitutionDatabase(fileURL: root.appendingPathComponent("substitutions.sqlite3"))
        let directory = root.appendingPathComponent("Substitutions", isDirectory: true)
        let archive = SubstitutionFileArchive(directory: directory)
        archive.ensureDirectoryExists()

        let start = Date()
        var entry = Substitution(triggerPhrase: "zed", replacement: "Zed", lastUpdated: start)
        database.save(entry)
        let inFlight = database.pendingExports()
        entry.replacement = "Zed editor"
        entry.lastUpdated = start.addingTimeInterval(1)
        database.save(entry)
        inFlight.forEach(database.markExported)

        #expect(database.pendingExports().count == 1, "the edit still owes its Record File")
        SubstitutionExporter.drain(database, to: archive)
        #expect(archive.scan().substitutions.map(\.replacement) == ["Zed editor"])
        #expect(database.pendingExports().isEmpty)
    }

    @Test("A newer Substitution delete made while a drain writes an older one still owes its Record File")
    func newerSubstitutionDeleteDuringDrainStaysOwed() throws {
        let root = makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let database = try SubstitutionDatabase(fileURL: root.appendingPathComponent("substitutions.sqlite3"))

        let id = UUID()
        let start = Date()
        database.delete(id: id, deletedAt: start)
        let inFlight = database.pendingExports()
        database.delete(id: id, deletedAt: start.addingTimeInterval(1))
        inFlight.forEach(database.markExported)

        let owed = database.pendingExports().compactMap { export -> Date? in
            guard case .tombstone(_, let deletedAt) = export else { return nil }
            return deletedAt
        }
        #expect(owed == [start.addingTimeInterval(1)])
    }
}
