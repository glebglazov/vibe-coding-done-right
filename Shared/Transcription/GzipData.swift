import Foundation

/// Unpacks a file published as `.gz`. Foundation inflates only the DEFLATE
/// stream inside one, so this steps over the header around it (RFC 1952).
nonisolated enum GzipData {
    enum Failure: Error {
        case notGzip
    }

    // MARK: - Constants
    private static let signature: [UInt8] = [0x1f, 0x8b, 0x08]
    private static let flagsOffset = 3
    private static let fixedHeaderByteCount = 10
    /// The checksum and the length that follow the stream.
    private static let trailerByteCount = 8

    private struct Flags: OptionSet {
        let rawValue: UInt8
        static let headerChecksum = Flags(rawValue: 1 << 1)
        static let extraField = Flags(rawValue: 1 << 2)
        static let fileName = Flags(rawValue: 1 << 3)
        static let comment = Flags(rawValue: 1 << 4)
    }

    static func unpacked(_ data: Data) throws -> Data {
        guard data.count > fixedHeaderByteCount + trailerByteCount, data.starts(with: signature) else {
            throw Failure.notGzip
        }
        let end = data.endIndex - trailerByteCount
        let flags = Flags(rawValue: data[data.startIndex + flagsOffset])
        var start = data.startIndex + fixedHeaderByteCount

        if flags.contains(.extraField) {
            guard start + 1 < end else { throw Failure.notGzip }
            start += 2 + Int(data[start]) + Int(data[start + 1]) << 8
        }
        for field in [Flags.fileName, .comment] where flags.contains(field) {
            guard start < end, let terminator = data[start..<end].firstIndex(of: 0) else { throw Failure.notGzip }
            start = terminator + 1
        }
        if flags.contains(.headerChecksum) { start += 2 }
        guard start < end else { throw Failure.notGzip }

        return try (data[start..<end] as NSData).decompressed(using: .zlib) as Data
    }
}
