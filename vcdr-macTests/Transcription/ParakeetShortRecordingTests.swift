import AVFoundation
import Foundation
import Testing
@testable import vcdr_mac

/// Parakeet refuses audio shorter than its minimum, so a short recording is
/// padded with silence before it is transcribed, and a longer one is not.
@Suite("Parakeet and short recordings")
struct ParakeetShortRecordingTests {

    private static let sampleRate: Double = 16000

    @Test("A recording shorter than Parakeet accepts is padded with silence to its minimum")
    func shortRecordingIsPadded() throws {
        let url = try Self.recording(seconds: 0.1)
        defer { try? FileManager.default.removeItem(at: url) }

        let samples = try #require(try ParakeetProvider.paddedSamples(ofShort: url))

        #expect(samples.count == ParakeetProvider.minimumSampleCount)
        #expect(samples.suffix(ParakeetProvider.minimumSampleCount / 2).allSatisfy { $0 == 0 })
    }

    @Test("A recording Parakeet accepts is read as it is")
    func longRecordingIsNotPadded() throws {
        let url = try Self.recording(seconds: 1)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(try ParakeetProvider.paddedSamples(ofShort: url) == nil)
    }

    /// A 16 kHz mono file of a constant non-zero level, the format a
    /// recording writes.
    private static func recording(seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("vcdr_parakeet_test_\(UUID().uuidString).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1))
        let frames = AVAudioFrameCount(seconds * sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try #require(buffer.floatChannelData?[0])
        for index in 0..<Int(frames) { samples[index] = 0.25 }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }
}
