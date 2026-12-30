import Foundation
import Testing
@testable import vcdr_ios

@Suite("TinyASR on the iPhone")
struct TinyASRLiveSessionTests {

    @Test("The iPhone offers TinyASR after Parakeet Ultra, and never GigaAM")
    func offeredModels() {
        #expect(Array(TranscriptionProviderRegistry.offeredModels.prefix(2)) == [.parakeetUltra, .tinyASR])
        #expect(!TranscriptionProviderRegistry.offeredModels.contains(.gigaAMv4))
    }

    @Test("An empty model directory is not an install")
    func emptyDirectoryIsNotInstalled() {
        let root = FileManager.default.temporaryDirectory.appending(path: "vcdr-tinyasr-\(UUID().uuidString)")
        #expect(!TinyASRProvider(modelRoot: root).isInstalled)
    }

    /// Delivering an empty transcript here would throw a dictation away without
    /// a word.
    @Test("Finishing before the model was ready is a failure, not an empty transcript")
    func finishWithoutModelFails() async {
        let root = FileManager.default.temporaryDirectory.appending(path: "vcdr-tinyasr-\(UUID().uuidString)")
        let session = TinyASRProvider(modelRoot: root).makeLiveSession(settings: .default, spellingHints: .none)
        await #expect(throws: TranscriptionError.self) { try await session.finish() }
    }
}
