import Foundation
import Testing
@testable import vcdr_ios

struct HostReturnURLsTests {
    @Test("every entry is a URL that iOS can open")
    func everyEntryParses() {
        for (bundleID, raw) in HostReturnURLs.urls {
            #expect(URL(string: raw)?.scheme?.isEmpty == false, "\(bundleID)")
        }
    }

    @Test("Messages comes back to the conversation, not to a new message")
    func messagesKeepsTheConversation() {
        #expect(HostReturnURLs.url(for: HostBundleID("com.apple.MobileSMS")!)?.scheme == "ichat")
    }

    @Test("an app whose URL leaves the user's screen has no return", arguments: [
        "com.apple.mobilesafari", "com.anthropic.claude", "com.stably.orca.mobile", "dev.muxify.app"
    ])
    func navigatingAppsStayOut(bundleID: String) {
        #expect(HostReturnURLs.url(for: HostBundleID(bundleID)!) == nil)
    }
}
