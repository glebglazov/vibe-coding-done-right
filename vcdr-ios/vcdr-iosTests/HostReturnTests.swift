import Foundation
import Observation
import Testing
@testable import vcdr_ios

@MainActor
@Observable
private final class FakeRun {
    var progress: HostReturnRunProgress = .arming
}

@MainActor
struct HostReturnTests {
    private static let ownBundleID = "glebglazov.vcdr-ios"
    private static let notes = HostBundleID("com.apple.mobilenotes")!

    @Test("a keyboard start opens the Host App's URL once audio flows", .timeLimit(.minutes(1)))
    func returnsOnceCapturing() async {
        let run = FakeRun()
        let (opened, openedSink) = AsyncStream.makeStream(of: URL.self)
        let hostReturn = HostReturn(
            ownBundleID: Self.ownBundleID,
            runProgress: { run.progress },
            openURL: { url in
                openedSink.yield(url)
                return true
            },
            isEnabled: { true }
        )

        hostReturn.recordDeepLinkArrived(from: Self.notes)
        run.progress = .capturing

        var urls = opened.makeAsyncIterator()
        #expect(await urls.next() == URL(string: "mobilenotes://"))
    }

    @Test("with no way back, a keyboard start stays in VCDR", arguments: [
        nil, HostBundleID("com.example.unknown"), HostBundleID("glebglazov.vcdr-ios")
    ])
    func staysWithoutAWayBack(host: HostBundleID?) async throws {
        #expect(try await openedURLs(from: host, isEnabled: true).isEmpty)
    }

    @Test("with the Diagnostics switch off, a keyboard start stays in VCDR")
    func switchOffStays() async throws {
        #expect(try await openedURLs(from: Self.notes, isEnabled: false).isEmpty)
    }

    private func openedURLs(from host: HostBundleID?, isEnabled: Bool) async throws -> [URL] {
        var opened: [URL] = []
        let hostReturn = HostReturn(
            ownBundleID: Self.ownBundleID,
            runProgress: { .capturing },
            openURL: { url in
                opened.append(url)
                return true
            },
            isEnabled: { isEnabled }
        )
        hostReturn.recordDeepLinkArrived(from: host)
        try await Task.sleep(for: .milliseconds(100))
        return opened
    }
}
