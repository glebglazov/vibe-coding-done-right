import Foundation
import Testing
@testable import vcdr_mac

@Suite("TinyASR on the Mac")
@MainActor
struct TinyASROnTheMacTests {

    @Test("The Mac offers TinyASR beside GigaAM, and Parakeet Ultra stays the Default")
    func offeredButNotTheDefault() {
        #expect(TranscriptionProviderRegistry.offeredModels.contains(.tinyASR))
        #expect(TranscriptionProviderRegistry.offeredModels.contains(.gigaAMv4))
        #expect(TranscriptionSettings.default.defaultModel == .parakeetUltra)
        #expect(TranscriptionProviderRegistry().provider(for: .tinyASR).model == .tinyASR)
    }

    @Test("An empty model directory is not an install")
    func emptyDirectoryIsNotInstalled() {
        let root = FileManager.default.temporaryDirectory.appending(path: "vcdr-tinyasr-\(UUID().uuidString)")
        let provider = TinyASRProvider(preparationQueue: ModelPreparationQueue(), modelRoot: root)

        #expect(!provider.isInstalled)
        #expect(provider.installedDirectory.deletingLastPathComponent().path == root.path)
    }
}
