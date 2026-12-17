import AVFoundation
import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// Drives the Recording Store on a real folder, the way the app hands it
/// finished recordings.
@MainActor
@Suite("FileRecordingStore")
struct FileRecordingStoreTests {

    private static let sampleRate: Double = 16_000
    private static let pollInterval: Duration = .milliseconds(10)
    private static let pollTimeout: Duration = .seconds(2)

    private let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("vcdr-recording-store-\(UUID().uuidString)", isDirectory: true)
    private let defaults = UserDefaults(suiteName: "vcdr.recording-store.\(UUID().uuidString)") ?? .standard

    private func makeStore(enabled: Bool = true) -> FileRecordingStore {
        let store = FileRecordingStore(storageRoot: root, defaults: defaults)
        store.isEnabled = enabled
        return store
    }

    /// A finished recording, as the recorder leaves it in the temp folder.
    private func makeRecording(seconds: Double = 1) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr_recording_\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: Self.sampleRate, channels: 1, interleaved: true
        ))
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let frames = AVAudioFrameCount(seconds * Self.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        try file.write(from: buffer)
        return url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    @Test("With the switch off, a finished recording is deleted and nothing is kept")
    func switchOffDeletes() async throws {
        let store = makeStore(enabled: false)
        let source = try makeRecording()

        await store.take(source, for: UUID())

        #expect(!exists(source))
        #expect(store.recordings.isEmpty)
    }

    @Test("With the switch on, a recording is kept under its History entry id, with its length")
    func switchOnKeeps() async throws {
        let store = makeStore()
        let id = UUID()
        let source = try makeRecording(seconds: 2)

        await store.take(source, for: id)

        let kept = try #require(store.recordings[id])
        #expect(!exists(source))
        #expect(kept.url.lastPathComponent == "\(id.uuidString).wav")
        #expect(kept.url.deletingLastPathComponent().lastPathComponent == "Recordings")
        #expect(exists(kept.url))
        #expect(kept.duration == .seconds(2))
    }

    @Test("A pin outlives a relaunch")
    func pinsSurviveARelaunch() async throws {
        let store = makeStore()
        let pinned = UUID()
        let other = UUID()
        await store.take(try makeRecording(), for: pinned)
        await store.take(try makeRecording(), for: other)
        await store.setPinned(true, for: pinned)

        let relaunched = makeStore()
        await relaunched.load()

        #expect(relaunched.recordings[pinned]?.isPinned == true)
        #expect(relaunched.recordings[other]?.isPinned == false)
        #expect(relaunched.summary.pinnedCount == 1)
    }

    @Test("Past the count cap, the oldest unpinned file is deleted from disk, and a pinned one stays")
    func rollingDeletionDeletesTheOldestFile() async throws {
        let store = makeStore()
        let ids = (0...RecordingStoreCap.fifty.count + 1).map { _ in UUID() }
        store.cap = .fifty
        await store.take(try makeRecording(), for: ids[0])
        await store.setPinned(true, for: ids[0])
        for id in ids.dropFirst() {
            await store.take(try makeRecording(seconds: 0.01), for: id)
        }

        #expect(store.recordings[ids[0]] != nil, "pinned")
        #expect(store.recordings[ids[1]] == nil, "oldest unpinned")
        #expect(!exists(RecordingDirectory(url: store.directory).fileURL(for: ids[1])))
        #expect(store.recordings.count == RecordingStoreCap.fifty.count + 1)
    }

    @Test("Deleting a History entry deletes its recording, pinned or not; Clear All deletes every recording")
    func historyDeletionTakesTheRecording() async throws {
        let store = makeStore()
        let historyRoot = root.appendingPathComponent("history")
        let local = FileHistoryStore(snapshot: FileHistoryStore.loadSnapshot(storageRoot: historyRoot))
        let history = RecordingAwareHistoryStore(history: local, recordingStore: store)
        let first = UUID()
        let second = UUID()
        for id in [first, second] {
            history.record(conversationID: id, inputSegments: [InputSegment(text: "words")], output: nil, label: nil)
            await store.take(try makeRecording(), for: id)
        }
        await store.setPinned(true, for: first)

        history.removeConversation(id: first)
        #expect(await poll { store.recordings[first] == nil })
        #expect(!exists(RecordingDirectory(url: store.directory).fileURL(for: first)))
        #expect(store.recordings[second] != nil)

        history.clearAll()
        #expect(await poll { store.recordings.isEmpty })
    }

    @Test("A recording that arrives after its History entry was deleted is not kept")
    func recordingAfterItsDeleteIsNotKept() async throws {
        let store = makeStore()
        let id = UUID()

        await store.delete(conversationID: id)
        await store.take(try makeRecording(), for: id)

        #expect(store.recordings[id] == nil)
        #expect(!exists(RecordingDirectory(url: store.directory).fileURL(for: id)))
    }

    @Test("At launch, recordings whose History entry is gone are deleted, pinned ones too")
    func orphansFromAnEarlierLaunchAreDeleted() async throws {
        let earlier = makeStore()
        let kept = UUID()
        let orphan = UUID()
        await earlier.take(try makeRecording(), for: kept)
        await earlier.take(try makeRecording(), for: orphan)
        await earlier.setPinned(true, for: orphan)

        let relaunched = makeStore()
        let takenThisLaunch = UUID()
        await relaunched.take(try makeRecording(), for: takenThisLaunch)
        await relaunched.deleteOrphans(keepingEntries: [kept])

        #expect(relaunched.recordings[kept] != nil)
        #expect(relaunched.recordings[orphan] == nil)
        #expect(!exists(RecordingDirectory(url: relaunched.directory).fileURL(for: orphan)))
        #expect(relaunched.recordings[takenThisLaunch] != nil, "its History entry may still be on its way")
        #expect(relaunched.summary.pinnedCount == 0)
    }

    @Test("Delete All right after launch deletes what earlier launches stored")
    func deleteAllAtLaunchReachesTheDisk() async throws {
        let earlier = makeStore()
        let id = UUID()
        await earlier.take(try makeRecording(), for: id)

        let relaunched = makeStore()
        await relaunched.deleteAll()

        #expect(relaunched.recordings.isEmpty)
        #expect(!exists(RecordingDirectory(url: relaunched.directory).fileURL(for: id)))
    }

    private func poll(_ condition: () -> Bool) async -> Bool {
        let start = ContinuousClock.now
        while start.duration(to: .now) < Self.pollTimeout {
            if condition() { return true }
            try? await Task.sleep(for: Self.pollInterval)
        }
        return condition()
    }
}
