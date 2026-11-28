import Foundation
import Testing
@testable import vcdr_mac

/// The app that hosts the unit tests shares its bundle ID and its Application
/// Support folder with the VCDR the person runs. It must leave that VCDR's
/// files alone.
@Suite("Test host")
struct TestHostTests {

    @Test("The test host writes its log outside the VCDR folder")
    func logIsOutsideTheVCDRFolder() {
        let log = LogBuffer.fileURLForTesting().standardizedFileURL.path
        let vcdrFolder = FileHistoryStore.localStorageRoot.standardizedFileURL.path

        #expect(!log.hasPrefix(vcdrFolder + "/"), "The test host writes to \(log)")
    }
}
