import Foundation
import Testing
@testable import vcdr_ios

@MainActor
struct HostAppLookupTests {
    @Test("the tap gets the host of now, not the one from when the keyboard appeared", .timeLimit(.minutes(1)))
    func tapAsksAgain() async {
        var answers = ["com.example.before", "com.example.now"]
        let (asked, askedSink) = AsyncStream.makeStream(of: Void.self)
        let lookup = HostAppLookup { _ in
            askedSink.yield()
            return answers.removeFirst()
        }

        lookup.keyboardAppeared()
        var asks = asked.makeAsyncIterator()
        await asks.next()

        #expect(await lookup.hostAtTap() == HostBundleID("com.example.now"))
    }

    @Test("after an ask that found no host, the tap does not wait for another", .timeLimit(.minutes(1)))
    func tapDoesNotWaitWhenThereIsNoHost() async {
        var timeouts: [TimeInterval] = []
        let (asked, askedSink) = AsyncStream.makeStream(of: Void.self)
        let lookup = HostAppLookup { timeout in
            timeouts.append(timeout)
            askedSink.yield()
            return nil
        }

        lookup.keyboardAppeared()
        var asks = asked.makeAsyncIterator()
        await asks.next()
        await Task.yield()

        #expect(await lookup.hostAtTap() == nil)
        #expect(timeouts == [HostAppLookup.warmUpTimeout])
    }

    @Test("a lookup that fails is a host with no name")
    func failureIsNoHost() async {
        let lookup = HostAppLookup { _ in throw CancellationError() }
        #expect(await lookup.hostAtTap() == nil)
    }
}
