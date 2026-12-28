import Testing
@testable import vcdr_ios

struct HostReturnDecisionTests {
    private func step(_ run: HostReturnRunProgress, deadlinePassed: Bool = false) -> HostReturnStep {
        HostReturnDecision.step(for: HostReturnInputs(run: run, deadlinePassed: deadlinePassed))
    }

    @Test("a Capturing run sends the user back")
    func returnsWhenCapturing() {
        #expect(step(.capturing) == .open)
    }

    @Test("the app does not leave while the run is still Arming")
    func waitsDuringArming() {
        #expect(step(.arming) == .wait)
    }

    @Test("Arming past the deadline keeps the user in VCDR")
    func armingPastDeadline() {
        #expect(step(.arming, deadlinePassed: true) == .stay(.notCapturing))
    }

    @Test("Stop or Cancel before the return cancels it")
    func endedRunCancels() {
        #expect(step(.ended) == .stay(.runEnded))
    }
}
