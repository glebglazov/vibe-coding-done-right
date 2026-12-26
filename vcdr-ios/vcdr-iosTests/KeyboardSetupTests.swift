import Foundation
import Testing
@testable import vcdr_ios

@MainActor
struct KeyboardSetupTests {
    private final class FakeReader: KeyboardAccessReader {
        var access: KeyboardAccess
        init(_ access: KeyboardAccess) { self.access = access }
        func read() -> KeyboardAccess { access }
    }

    private let reader = FakeReader(.keyboardOff)
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "KeyboardSetupTests.\(UUID().uuidString)"))
    }

    /// A new instance over the same defaults is what the user gets after iOS ends the app.
    private func launch(_ access: KeyboardAccess, isRunActive: Bool = false) -> KeyboardSetup {
        reader.access = access
        let setup = KeyboardSetup(reader: reader, userDefaults: defaults)
        setup.appBecameActive(isRunActive: isRunActive)
        return setup
    }

    @Test("the sheet opens by itself at the first launch only, and the card stays")
    func opensOnce() {
        let first = launch(.keyboardOff)
        #expect(first.isSheetPresented)
        #expect(first.showsCard)

        let second = launch(.keyboardOff)
        #expect(!second.isSheetPresented)
        #expect(second.showsCard)
    }

    @Test("a user whose keyboard already works sees nothing")
    func nothingWhenReady() {
        let setup = launch(.ready)
        #expect(!setup.isSheetPresented)
        #expect(!setup.showsCard)
    }

    @Test("a closed card comes back at the next visit")
    func closedCardComesBack() {
        let setup = launch(.fullAccessOff)
        setup.closeCard()
        #expect(!setup.showsCard)
        // Control Center and alerts make the app active again without a new visit.
        setup.appBecameActive(isRunActive: false)
        #expect(!setup.showsCard)

        setup.appEnteredBackground()
        setup.appBecameActive(isRunActive: false)
        #expect(setup.showsCard)
    }

    @Test("the open sheet follows the switches when the user comes back from Settings")
    func openSheetFollowsAccess() {
        let setup = launch(.keyboardOff)
        reader.access = .fullAccessOff
        setup.appBecameActive(isRunActive: false)
        #expect(setup.isSheetPresented)
        #expect(setup.access == .fullAccessOff)
    }

    @Test("after Settings, the launch with Full Access shows the ready step one time")
    func readyStepShowsOnce() {
        launch(.keyboardOff).willOpenSettings()

        let back = launch(.ready)
        #expect(back.isSheetPresented)
        back.isSheetPresented = false
        back.finishIfReady()

        #expect(!launch(.ready).isSheetPresented)
    }

    @Test("closing the sheet before the last switch keeps the ready step due")
    func readyStepStaysDue() {
        let setup = launch(.fullAccessOff)
        setup.willOpenSettings()
        setup.isSheetPresented = false
        setup.finishIfReady()
        #expect(launch(.ready).isSheetPresented)
    }

    @Test("a start from the keyboard cancels the ready step")
    func keyboardStartCancels() {
        launch(.keyboardOff).willOpenSettings()
        let setup = launch(.ready)
        setup.keyboardStartedRun()
        #expect(!setup.isSheetPresented)
        #expect(!launch(.ready).isSheetPresented)
    }

    @Test("a run postpones the sheet to a later visit")
    func runPostponesSheet() {
        #expect(!launch(.keyboardOff, isRunActive: true).isSheetPresented)
        #expect(launch(.keyboardOff).isSheetPresented)
    }

    @Test("the setup page in Settings keeps the sheet away")
    func pageKeepsSheetAway() {
        _ = launch(.fullAccessOff)
        let setup = launch(.fullAccessOff)
        setup.willOpenSettings()
        setup.pageAppeared()
        reader.access = .ready
        setup.appBecameActive(isRunActive: false)
        #expect(!setup.isSheetPresented)
        setup.pageDisappeared()
        #expect(!launch(.ready).isSheetPresented)
    }
}
