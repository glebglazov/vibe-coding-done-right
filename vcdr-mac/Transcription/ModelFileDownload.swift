import CryptoKit
import Foundation

/// One file of a model published as plain files: what it is called, and what
/// it must weigh and hash to once it is here.
nonisolated struct PublishedModelFile: Sendable {
    let name: String
    let byteCount: Int64
    let sha256: String
}

/// Fetches a model that no SDK downloads for the app. Each file is checked
/// against its hash before it moves into the model's directory, so a file in
/// there arrived whole, and a download that stops halfway resumes at the first
/// missing file.
nonisolated struct ModelFileDownload: Sendable {
    let files: [PublishedModelFile]
    /// The published folder the files are read from.
    let source: URL
    let directory: URL

    enum Failure: Error, Equatable {
        case badResponse(file: String, status: Int)
        case wrongContent(file: String)
    }

    // MARK: - Constants
    private static let successStatusCodes = 200..<300
    private static let hashChunkByteCount = 4 * 1024 * 1024

    var isComplete: Bool {
        files.allSatisfy(isInPlace)
    }

    /// Fetches what is missing. `onProgress` gets the share of all the bytes
    /// that is here, from 0 to 1.
    func run(onProgress: @escaping @Sendable (Double) -> Void) async throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let totalByteCount = Double(files.reduce(0) { $0 + $1.byteCount })
        var arrivedByteCount: Int64 = 0
        for file in files {
            if !isInPlace(file) {
                let arrivedBefore = Double(arrivedByteCount)
                try await fetch(file) { fraction in
                    onProgress((arrivedBefore + fraction * Double(file.byteCount)) / totalByteCount)
                }
            }
            arrivedByteCount += file.byteCount
            onProgress(Double(arrivedByteCount) / totalByteCount)
        }
    }

    /// Deletes each file whose content is no longer what was published, so the
    /// next `run` fetches it again. Reads every byte of the model.
    func discardDamagedFiles() async throws {
        try await withThrowingBlockingTask(qos: .init(Task.currentPriority)) {
            for file in files where isInPlace(file) {
                let location = directory.appending(path: file.name)
                if try Self.sha256(of: location) != file.sha256 {
                    try FileManager.default.removeItem(at: location)
                }
            }
        }
    }

    private func isInPlace(_ file: PublishedModelFile) -> Bool {
        let path = directory.appending(path: file.name).path
        let size = try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64
        return size == file.byteCount
    }

    private func fetch(_ file: PublishedModelFile, onProgress: @escaping @Sendable (Double) -> Void) async throws {
        let (download, response) = try await URLSession.shared.download(
            from: source.appending(path: file.name),
            delegate: DownloadProgressReporter(onProgress: onProgress)
        )
        defer { try? FileManager.default.removeItem(at: download) }
        if let status = (response as? HTTPURLResponse)?.statusCode, !Self.successStatusCodes.contains(status) {
            throw Failure.badResponse(file: file.name, status: status)
        }
        let hash = try await withThrowingBlockingTask(qos: .init(Task.currentPriority)) { try Self.sha256(of: download) }
        guard hash == file.sha256 else { throw Failure.wrongContent(file: file.name) }

        let destination = directory.appending(path: file.name)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: download, to: destination)
    }

    private static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: hashChunkByteCount), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// Reports how far one download is. The async download API never calls the
/// delegate's byte-count methods, so this watches the task's own `Progress`.
private nonisolated final class DownloadProgressReporter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void
    /// Written once, before the task starts, and kept so the observation lives
    /// as long as the download.
    private var observation: NSKeyValueObservation?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.progress.observe(\.fractionCompleted) { [onProgress] progress, _ in
            onProgress(progress.fractionCompleted)
        }
    }
}
