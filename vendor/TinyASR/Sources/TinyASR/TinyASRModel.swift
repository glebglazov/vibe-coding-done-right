import CTinyASR
import Foundation

/// Why TinyASR refused, in its own words.
public struct TinyASRError: Error, LocalizedError {
    public let reason: String
    public var errorDescription: String? { reason }
}

/// TinyASR's recognizer and its voice detector, loaded. One serves every
/// recording, and each recording gets a recognition of its own.
///
/// Sendable because the model does not change after `init`: a recognition keeps
/// everything it writes to itself.
public final class TinyASRModel: @unchecked Sendable {
    /// The audio every call takes: mono, at this rate.
    public static let sampleRate = 16_000

    let handle: OpaquePointer

    /// Loads both models from the bytes of their unpacked files, which TinyASR
    /// copies. Blocks for as long as the load takes.
    public init(recognizer: Data, voiceDetector: Data, threadCount: Int) throws {
        handle = try reportingErrors { reason, capacity in
            recognizer.withUnsafeBytes { recognizer in
                voiceDetector.withUnsafeBytes { voiceDetector in
                    tinyasr_load(
                        recognizer.bindMemory(to: UInt8.self).baseAddress, recognizer.count,
                        voiceDetector.bindMemory(to: UInt8.self).baseAddress, voiceDetector.count,
                        reason, capacity
                    )
                }
            }
        }
        // Allowed only while nothing is being recognized, so it is done here.
        tinyasr_set_threads(handle, UInt32(threadCount))
    }

    deinit {
        tinyasr_free(handle)
    }
}

/// Runs a C call that returns nil and writes its reason into a buffer.
func reportingErrors(
    _ call: (_ reason: UnsafeMutablePointer<CChar>, _ capacity: Int) -> OpaquePointer?
) throws -> OpaquePointer {
    var reason = [CChar](repeating: 0, count: 512)
    let result = reason.withUnsafeMutableBufferPointer { buffer in
        buffer.baseAddress.flatMap { call($0, buffer.count) }
    }
    guard let result else {
        throw TinyASRError(reason: String(cString: reason))
    }
    return result
}
