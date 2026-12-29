import Foundation
import Testing
@testable import vcdr_mac

@Suite("GigaAM on the Mac")
@MainActor
struct GigaAMTests {

    @Test("The Mac offers GigaAM, and Parakeet Ultra stays the Default")
    func offeredButNotTheDefault() {
        #expect(TranscriptionProviderRegistry.offeredModels.contains(.gigaAMv4))
        #expect(TranscriptionSettings.default.defaultModel == .parakeetUltra)
        #expect(TranscriptionProviderRegistry().provider(for: .gigaAMv4).model == .gigaAMv4)
    }

    @Test("Its settings screen says which languages it knows and what it can leave out")
    func explainsItself() {
        guard case .nothing(let reason) = TranscriptionModelFamily.gigaAM.capabilities else {
            Issue.record("GigaAM declares no Capability, so it owes an explanation")
            return
        }
        #expect(reason.contains("Russian and English only"))
        #expect(reason.contains("leave out English words"))
        #expect(reason.contains("Dictionary"))
    }

    @Test("A recording too short for the model is padded with silence, and a longer one is not")
    func shortRecordingIsPadded() {
        let short = GigaAMProvider.padded([0.25])
        #expect(short.count == GigaAMProvider.minimumSampleCount)
        #expect(short.first == 0.25)
        #expect(short.dropFirst().allSatisfy { $0 == 0 })
        #expect(GigaAMProvider.padded([]).count == GigaAMProvider.minimumSampleCount)

        let long = [Float](repeating: 0.25, count: GigaAMProvider.minimumSampleCount + 1)
        #expect(GigaAMProvider.padded(long) == long)
    }

    @Test("An empty model directory is not an install")
    func emptyDirectoryIsNotInstalled() {
        let root = FileManager.default.temporaryDirectory.appending(path: "vcdr-gigaam-\(UUID().uuidString)")
        let provider = GigaAMProvider(preparationQueue: ModelPreparationQueue(), modelRoot: root)

        #expect(!provider.isInstalled)
        #expect(provider.installedDirectory.deletingLastPathComponent().path == root.path)
    }
}
