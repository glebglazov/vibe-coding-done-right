import AVFoundation
import Foundation
import Testing
@testable import vcdr_mac

/// What a recording writes from the buffers a microphone delivers: the file
/// transcription reads, the waveform level, and when sound first arrived.
/// The buffers are synthetic, in a common device format (48 kHz float
/// stereo), so no microphone grant is needed.
@Suite("Recording file from microphone buffers")
struct RecordingFileWriterTests {

    private static let deviceRate: Double = 48000
    private static let deviceChannels: AVAudioChannelCount = 2
    /// 100 ms per buffer, about what a tap delivers.
    private static let framesPerBuffer: AVAudioFrameCount = 4800
    private static let toneFrequency: Double = 440
    private static let toneAmplitude: Float = 0.5
    /// One output frame per 10 ms of slack for the resampler's edges.
    private static let lengthTolerance: AVAudioFramePosition = 160
    private static let frequencyTolerance: Double = 10

    @Test("A 48 kHz stereo tone becomes a 16 kHz mono 16-bit WAV of the same length with the tone in it")
    func toneSurvivesConversion() throws {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try RecordingFileWriter(url: url, source: "test", startedAt: .now)

        let seconds = 2
        for _ in 0..<(seconds * 10) { writer.append(Self.tone()) }
        writer.finish()

        let file = try AVAudioFile(forReading: url)
        #expect(file.fileFormat.sampleRate == 16000)
        #expect(file.fileFormat.channelCount == 1)
        #expect(file.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int == 16)
        #expect(file.fileFormat.settings[AVLinearPCMIsFloatKey] as? Bool == false)
        #expect(abs(file.length - AVAudioFramePosition(seconds * 16000)) <= Self.lengthTolerance)
        let frequency = try Self.dominantFrequency(of: file)
        #expect(abs(frequency - Self.toneFrequency) <= Self.frequencyTolerance)
    }

    @Test("A tone on the second channel only still reaches the mono file")
    func secondChannelIsKept() throws {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try RecordingFileWriter(url: url, source: "test", startedAt: .now)

        for _ in 0..<10 { writer.append(Self.tone(inChannels: [1])) }
        writer.finish()

        let file = try AVAudioFile(forReading: url)
        let frequency = try Self.dominantFrequency(of: file)
        #expect(abs(frequency - Self.toneFrequency) <= Self.frequencyTolerance)
    }

    @Test("A short recording is written at its own length")
    func shortRecordingKeepsItsLength() throws {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try RecordingFileWriter(url: url, source: "test", startedAt: .now)

        writer.append(Self.tone())
        writer.finish()

        let file = try AVAudioFile(forReading: url)
        let expected = AVAudioFramePosition(Double(Self.framesPerBuffer) * file.fileFormat.sampleRate / Self.deviceRate)
        #expect(abs(file.length - expected) <= Self.lengthTolerance)
    }

    @Test("The level rises for a loud buffer and drops for silence")
    func levelFollowsLoudness() throws {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try RecordingFileWriter(url: url, source: "test", startedAt: .now)

        writer.append(Self.silence())
        let quiet = writer.level
        writer.append(Self.tone())
        let loud = writer.level
        writer.finish()

        #expect(quiet == 0)
        #expect(loud > 0.8)
    }

    @Test("The time to the first sound is reported once sound arrives, not for silence")
    func firstSoundIsReported() throws {
        let url = Self.temporaryURL()
        defer { try? FileManager.default.removeItem(at: url) }
        let warmUp = Duration.milliseconds(300)
        let writer = try RecordingFileWriter(url: url, source: "test", startedAt: .now - warmUp)

        for _ in 0..<3 { writer.append(Self.silence()) }
        #expect(writer.firstSoundDelay == nil)
        writer.append(Self.tone())
        writer.finish()

        let delay = try #require(writer.firstSoundDelay)
        #expect(delay >= warmUp)
    }

    // MARK: - Synthetic device buffers

    private static var deviceFormat: AVAudioFormat {
        AVAudioFormat(standardFormatWithSampleRate: deviceRate, channels: deviceChannels)!
    }

    private static func silence() -> AVAudioPCMBuffer {
        let buffer = AVAudioPCMBuffer(pcmFormat: deviceFormat, frameCapacity: framesPerBuffer)!
        buffer.frameLength = framesPerBuffer
        return buffer
    }

    /// 100 ms of the tone in `channels`, silence in the others. Each buffer
    /// holds a whole number of cycles (44), so buffers join without a seam.
    private static func tone(inChannels channels: [Int] = Array(0..<Int(deviceChannels))) -> AVAudioPCMBuffer {
        let buffer = silence()
        for channel in channels {
            let samples = buffer.floatChannelData![channel]
            for index in 0..<Int(framesPerBuffer) {
                let phase = 2 * Double.pi * toneFrequency * Double(index) / deviceRate
                samples[index] = toneAmplitude * Float(sin(phase))
            }
        }
        return buffer
    }

    /// Counts rising zero crossings across the file, one per cycle.
    private static func dominantFrequency(of file: AVAudioFile) throws -> Double {
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        var rising = 0
        for index in 1..<samples.count where samples[index - 1] < 0 && samples[index] >= 0 {
            rising += 1
        }
        return Double(rising) / (Double(samples.count) / file.processingFormat.sampleRate)
    }

    private static func temporaryURL() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("vcdr_writer_test_\(UUID().uuidString).wav")
    }
}
