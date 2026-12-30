import CTinyASR
import Foundation

/// TinyASR's own pass over finished audio, piece by piece.
final class FileDecoding {
    private let handle: OpaquePointer
    /// Holds the model while this decodes with it.
    private let model: TinyASRModel
    private let leadIn: Double

    /// `leadIn` is the silence put before the audio, in seconds. Word times are
    /// given as if it was not there.
    init(model: TinyASRModel, language: String, context: String, leadIn: Double = 0) throws {
        self.model = model
        self.leadIn = leadIn
        // Beam 0 is TinyASR's default width. Width 1 ignores the context.
        handle = try reportingErrors { tinyasr_file_new(model.handle, language, 0, $0, $1) }
        if !context.isEmpty {
            tinyasr_file_set_context(handle, context, nil, nil, 0)
        }
        if leadIn > 0 {
            push([Float](repeating: 0, count: Int(leadIn * Double(TinyASRModel.sampleRate)))[...])
        }
    }

    deinit {
        tinyasr_file_free(handle)
    }

    func push(_ samples: ArraySlice<Float>) {
        samples.withUnsafeBufferPointer { tinyasr_file_push(handle, $0.baseAddress, $0.count) }
    }

    func finish() {
        tinyasr_file_finish(handle)
    }

    /// The next piece's words, or nil at the end.
    func next() throws -> [TinyASRWord]? {
        guard let json = tinyasr_file_next(handle) else { return nil }
        return try [TinyASRWord](json: json).map { $0.shifted(by: -leadIn) }
    }
}
