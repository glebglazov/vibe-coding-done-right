import AVFoundation
import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

@MainActor
@Suite("RecordingPlayer")
struct RecordingPlayerTests {

    private static let sampleRate: Double = 16_000
    private static let pollInterval: Duration = .milliseconds(20)
    private static let pollTimeout: Duration = .seconds(3)

    /// A silent recording, so the test plays nothing anyone hears.
    private func silentRecording(seconds: Double) throws -> StoredRecording {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("vcdr-player-\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatInt16, sampleRate: Self.sampleRate, channels: 1, interleaved: true
        ))
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        let frames = AVAudioFrameCount(seconds * Self.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        try file.write(from: buffer)
        return StoredRecording(id: UUID(), url: url, byteCount: 0, duration: .seconds(seconds), storedAt: Date(), isPinned: false)
    }

    @Test("Play, then play another: only the second plays; toggling it again stops")
    func onlyOneRecordingPlays() throws {
        let player = RecordingPlayer()
        let first = try silentRecording(seconds: 5)
        let second = try silentRecording(seconds: 5)

        player.toggle(first)
        #expect(player.playingID == first.id)
        player.toggle(second)
        #expect(player.playingID == second.id)
        player.toggle(second)
        #expect(player.playingID == nil)
    }

    @Test("A recording that plays to its end is no longer playing")
    func playingEnds() async throws {
        let player = RecordingPlayer()
        let short = try silentRecording(seconds: 0.2)

        player.toggle(short)
        #expect(player.playingID == short.id)

        let start = ContinuousClock.now
        while player.playingID != nil, start.duration(to: .now) < Self.pollTimeout {
            try await Task.sleep(for: Self.pollInterval)
        }
        #expect(player.playingID == nil)
    }
}
