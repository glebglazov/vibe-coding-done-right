import Foundation

/// How much the Recording Store keeps: at most `count` unpinned recordings,
/// and at most `byteLimit` bytes for all of them, pinned ones included.
/// Each choice pairs a count with the size that count of one-minute
/// dictations takes, so neither limit is the only one that ever acts.
nonisolated enum RecordingStoreCap: String, CaseIterable, Codable, Sendable, Identifiable {
    case fifty
    case oneHundred
    case twoHundred
    case threeHundred

    // MARK: - Constants

    static let `default`: RecordingStoreCap = .oneHundred
    private static let bytesPerMegabyte: Int64 = 1_000_000

    var id: String { rawValue }

    var count: Int {
        switch self {
        case .fifty: 50
        case .oneHundred: 100
        case .twoHundred: 200
        case .threeHundred: 300
        }
    }

    var byteLimit: Int64 {
        let megabytes: Int64 = switch self {
        case .fifty: 250
        case .oneHundred: 500
        case .twoHundred: 1_000
        case .threeHundred: 1_500
        }
        return megabytes * Self.bytesPerMegabyte
    }

    /// "100 recordings or 500 MB".
    var label: String {
        let size = ByteCountFormatter.string(fromByteCount: byteLimit, countStyle: .file)
        return "\(count) recordings or \(size)"
    }
}
