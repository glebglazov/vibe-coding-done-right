import AVFoundation
import Foundation
import OSLog

/// Turns one recording's microphone buffers into the file transcription
/// reads: a 16 kHz mono 16-bit WAV, whatever format the device delivers. It
/// also measures the level the waveform shows and when sound first arrived.
///
/// The engine's tap calls `append` on its own thread while the main actor
/// reads `level` and calls `finish`, so all state sits behind one lock.
nonisolated final class RecordingFileWriter: @unchecked Sendable {

    // MARK: - Constants

    /// Parakeet's native sample rate. Whisper resamples to the same rate.
    static let sampleRate: Double = 16000
    /// FluidAudio's Parakeet refuses audio shorter than 0.3 s
    /// (`ASRConstants.minimumAudioDurationSeconds`), so a shorter recording
    /// is padded with silence to one second at 16 kHz.
    static let minimumFrameCount: AVAudioFrameCount = 16000
    private static let channelCount: AVAudioChannelCount = 1
    private static let bitDepth = 16
    /// The meter maps this many decibels below full scale onto 0–1, the
    /// range the waveform is tuned for.
    private static let decibelFloor: Float = 60
    /// A buffer whose loudest sample stays under this (about -78 dBFS) is
    /// silence: a device that is still warming up delivers zeros.
    private static let nonSilentPeak: Int16 = 4
    /// Output frames per call while the converter hands back what it holds.
    private static let flushFrameCapacity: AVAudioFrameCount = 1024

    private struct State {
        var file: AVAudioFile?
        var converter: AVAudioConverter?
        var framesWritten: AVAudioFramePosition = 0
        var level: Float = 0
        var firstSoundDelay: Duration?
    }

    private let lock = NSLock()
    private var state: State
    private let outputFormat: AVAudioFormat
    private let url: URL
    /// The input device, as the log names it.
    private let source: String
    private let startedAt: ContinuousClock.Instant

    init(url: URL, source: String, startedAt: ContinuousClock.Instant) throws {
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: Self.sampleRate,
            AVNumberOfChannelsKey: Self.channelCount,
            AVLinearPCMBitDepthKey: Self.bitDepth,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatInt16, interleaved: true)
        self.state = State(file: file)
        self.outputFormat = file.processingFormat
        self.url = url
        self.source = source
        self.startedAt = startedAt
    }

    /// The newest buffer's loudness, 0.0–1.0 on a square-root curve so
    /// speech fills most of the range.
    var level: Float { lock.withLock { state.level } }

    /// How long after the start the first sound arrived. Nil until then.
    var firstSoundDelay: Duration? { lock.withLock { state.firstSoundDelay } }

    /// Converts and writes one buffer. A buffer after `finish` is dropped.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard state.file != nil, let converter = converter(for: buffer.format) else { return }
            let ratio = Self.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up))
            let input = OneShotInput(buffer)
            drain(converter, capacity: max(capacity, 1)) { _, status in input.next(status) }
        }
    }

    /// Writes what the converter still holds, pads a short recording, and
    /// closes the file. Later calls change nothing.
    func finish() {
        lock.withLock {
            guard let file = state.file else { return }
            if let converter = state.converter {
                drain(converter, capacity: Self.flushFrameCapacity) { _, status in
                    status.pointee = .endOfStream
                    return nil
                }
            }
            padToMinimumLength()
            file.close()
            state.file = nil
            logSummary()
        }
    }

    // MARK: - Conversion (lock held)

    private func converter(for format: AVAudioFormat) -> AVAudioConverter? {
        if let converter = state.converter, converter.inputFormat == format { return converter }
        guard let converter = AVAudioConverter(from: format, to: outputFormat) else {
            Logger.recording.error("No converter from \(format) to the recording format")
            return nil
        }
        // Mixes every input channel into the mono file, instead of keeping
        // channel 1, which may be silent on a multi-channel device.
        converter.downmix = true
        state.converter = converter
        return converter
    }

    private func drain(
        _ converter: AVAudioConverter,
        capacity: AVAudioFrameCount,
        input: @escaping AVAudioConverterInputBlock
    ) {
        while let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) {
            var error: NSError?
            let status = converter.convert(to: output, error: &error, withInputFrom: input)
            if output.frameLength > 0 { write(output) }
            if let error { Logger.recording.error("Audio conversion failed: \(error)") }
            guard status == .haveData else { return }
        }
    }

    private func write(_ buffer: AVAudioPCMBuffer) {
        guard let file = state.file else { return }
        do {
            try file.write(from: buffer)
            state.framesWritten += AVAudioFramePosition(buffer.frameLength)
        } catch {
            Logger.recording.error("Could not write recording audio: \(error)")
        }
        measure(buffer)
    }

    private func measure(_ buffer: AVAudioPCMBuffer) {
        guard let samples = buffer.int16ChannelData?[0], buffer.frameLength > 0 else { return }
        let frames = UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))
        var sumOfSquares: Float = 0
        var peak: Int16 = 0
        for sample in frames {
            let normalized = Float(sample) / Float(Int16.max)
            sumOfSquares += normalized * normalized
            peak = max(peak, sample == .min ? .max : abs(sample))
        }
        let rms = sqrt(sumOfSquares / Float(frames.count))
        let decibels = 20 * log10(max(rms, .leastNormalMagnitude))
        state.level = sqrt(max(0, (decibels + Self.decibelFloor) / Self.decibelFloor))

        if state.firstSoundDelay == nil, peak >= Self.nonSilentPeak {
            let delay = startedAt.duration(to: .now)
            state.firstSoundDelay = delay
            Logger.recording.info("First sound \(delay) after the start, from \(source)")
        }
    }

    private func padToMinimumLength() {
        let missing = AVAudioFramePosition(Self.minimumFrameCount) - state.framesWritten
        guard missing > 0,
              let silence = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: AVAudioFrameCount(missing))
        else { return }
        // A new PCM buffer is zero-filled, which is silence.
        silence.frameLength = silence.frameCapacity
        write(silence)
        Logger.recording.info("Padded short recording to \(Self.minimumFrameCount) frames")
    }

    private func logSummary() {
        let seconds = Double(state.framesWritten) / Self.sampleRate
        let sound = state.firstSoundDelay.map { "first sound after \($0)" } ?? "no sound"
        Logger.recording.info("Recorded \(seconds) s from \(source), \(sound): \(url.lastPathComponent)")
    }
}

/// Hands the converter one buffer, then reports that no more input is ready
/// until the next `append`.
private nonisolated final class OneShotInput {
    private var buffer: AVAudioPCMBuffer?

    init(_ buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    func next(_ status: UnsafeMutablePointer<AVAudioConverterInputStatus>) -> AVAudioBuffer? {
        guard let buffer else {
            status.pointee = .noDataNow
            return nil
        }
        self.buffer = nil
        status.pointee = .haveData
        return buffer
    }
}
