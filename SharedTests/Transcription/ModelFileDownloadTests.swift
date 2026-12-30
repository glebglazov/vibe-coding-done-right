import CryptoKit
import Foundation
import Testing
#if os(macOS)
@testable import vcdr_mac
#elseif os(iOS)
@testable import vcdr_ios
#endif

/// Downloads from a folder on this disk, which `URLSession` reads the same way
/// it reads a server.
@Suite("Downloading a model published as files")
struct ModelFileDownloadTests {

    private struct Environment {
        let root = FileManager.default.temporaryDirectory.appending(path: "vcdr-download-\(UUID().uuidString)")
        var source: URL { root.appending(path: "published") }
        var directory: URL { root.appending(path: "models/gigaam") }

        func publish(_ content: String, as name: String, expecting expected: String? = nil) throws -> PublishedModelFile {
            try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
            try Data(content.utf8).write(to: source.appending(path: name))
            let data = Data((expected ?? content).utf8)
            return PublishedModelFile(
                name: name,
                byteCount: Int64(data.count),
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            )
        }

        func download(_ files: [PublishedModelFile]) -> ModelFileDownload {
            ModelFileDownload(files: files, source: source, directory: directory)
        }

        func installed(_ name: String) -> String? {
            try? String(contentsOf: directory.appending(path: name), encoding: .utf8)
        }

        func cleanup() { try? FileManager.default.removeItem(at: root) }
    }

    private final class ProgressLog: @unchecked Sendable {
        private let lock = NSLock()
        private var fractions: [Double] = []
        func record(_ fraction: Double) { lock.withLock { fractions.append(fraction) } }
        var last: Double? { lock.withLock { fractions.last } }
    }

    @Test("Every file lands in the model's directory, and the install is then complete")
    func filesLand() async throws {
        let env = Environment()
        defer { env.cleanup() }
        let download = env.download([try env.publish("weights", as: "encoder"), try env.publish("a b c", as: "tokens")])
        #expect(!download.isComplete)

        let progress = ProgressLog()
        try await download.run { progress.record($0) }

        #expect(download.isComplete)
        #expect(env.installed("encoder") == "weights")
        #expect(env.installed("tokens") == "a b c")
        #expect(progress.last == 1)
    }

    @Test("A file with the wrong content is refused, and the files before it are kept")
    func wrongContentIsRefused() async throws {
        let env = Environment()
        defer { env.cleanup() }
        let download = env.download([
            try env.publish("weights", as: "encoder"),
            try env.publish("damaged", as: "decoder", expecting: "correct")
        ])

        await #expect(throws: ModelFileDownload.Failure.wrongContent(file: "decoder")) {
            try await download.run { _ in }
        }

        #expect(!download.isComplete)
        #expect(env.installed("encoder") == "weights")
        #expect(env.installed("decoder") == nil)
    }

    @Test("A file damaged after its install, at the same size, is fetched again")
    func damagedFileIsRepaired() async throws {
        let env = Environment()
        defer { env.cleanup() }
        let download = env.download([try env.publish("weights", as: "encoder"), try env.publish("a b c", as: "tokens")])
        try await download.run { _ in }
        try Data("a b X".utf8).write(to: env.directory.appending(path: "tokens"))

        try await download.discardDamagedFiles()

        #expect(!download.isComplete)
        #expect(env.installed("encoder") == "weights")
        try await download.run { _ in }
        #expect(env.installed("tokens") == "a b c")
    }

    @Test("A second run fetches only what is missing, and replaces a file cut short")
    func secondRunResumes() async throws {
        let env = Environment()
        defer { env.cleanup() }
        let encoder = try env.publish("weights", as: "encoder")
        let decoder = try env.publish("decoder", as: "decoder")
        try await env.download([encoder]).run { _ in }
        try Data("dec".utf8).write(to: env.directory.appending(path: "decoder"))
        // Gone from the source, so fetching it again would fail.
        try FileManager.default.removeItem(at: env.source.appending(path: "encoder"))

        try await env.download([encoder, decoder]).run { _ in }

        #expect(env.installed("decoder") == "decoder")
    }
}
