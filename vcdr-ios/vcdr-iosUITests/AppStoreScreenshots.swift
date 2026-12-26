import XCTest

/// Opens each screen of the App Store listing and saves it as a PNG.
/// `scripts/app-store-screenshots` prepares the simulator (sample History, speech
/// model, keyboard) and gives the folder. Without the folder the test is skipped.
final class AppStoreScreenshots: XCTestCase {
    // MARK: - Constants

    private static let folderKey = "SCREENSHOT_DIR"
    private static let launchTimeout: TimeInterval = 90
    private static let screenTimeout: TimeInterval = 15
    private static let rowTimeout: TimeInterval = 3
    private static let keyboardBundleName = "VCDR"
    private static let maxScrolls = 8
    private static let maxRounds = 12
    private static let reminder = "Book a table for Friday"
    private static let expandTime: TimeInterval = 1

    private var folder = URL(fileURLWithPath: "/")

    override func setUpWithError() throws {
        continueAfterFailure = false
        guard let path = ProcessInfo.processInfo.environment[Self.folderKey] else {
            throw XCTSkip("Run scripts/app-store-screenshots")
        }
        folder = URL(fileURLWithPath: path, isDirectory: true)
    }

    @MainActor
    func testAppScreens() throws {
        // Without Full Access, the keyboard setup covers the main screen.
        allowFullAccess()
        // From the Home Screen, so that the status bar has no link back to Settings.
        XCUIDevice.shared.press(.home)
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.staticTexts["READY"].waitForExistence(timeout: Self.launchTimeout))
        XCTAssertTrue(app.staticTexts["Model warming"].waitForNonExistence(timeout: Self.launchTimeout))
        try save("2-ready")

        app.buttons["clock.arrow.circlepath"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["HISTORY"].waitForExistence(timeout: Self.screenTimeout))
        try save("3-history")
        app.buttons["Done"].firstMatch.tap()

        app.buttons["gearshape"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: Self.screenTimeout))
        try save("4-styles")

        let transcription = app.buttons["Transcription"].firstMatch
        for _ in 0..<Self.maxScrolls where !(transcription.exists && transcription.isHittable) { app.swipeUp() }
        transcription.tap()
        XCTAssertTrue(app.navigationBars["Transcription"].waitForExistence(timeout: Self.screenTimeout))
        try save("5-models")
    }

    /// The keyboard with Full Access, in Reminders, because the simulator has no Notes.
    @MainActor
    func testKeyboard() throws {
        allowFullAccess()
        // The status bar names the last app. VCDR looks better there than Settings.
        XCUIApplication().launch()
        let host = XCUIApplication(bundleIdentifier: "com.apple.reminders")
        host.launch()
        let start = host.descendants(matching: .any).matching(NSPredicate(format: "label == 'Start'")).firstMatch
        // Each round answers what is on screen: a welcome, an iCloud alert or a tip that
        // can come late, the number keys (no globe there on iPad), the globe, the add button.
        for _ in 0..<Self.maxRounds where !start.waitForExistence(timeout: Self.rowTimeout) {
            let later = host.alerts.buttons["Not Now"].firstMatch
            let steps = ["Continue", "letters", "Next keyboard", "New Reminder"].map { host.buttons[$0].firstMatch }
            if later.exists { later.tap() } else if let step = steps.first(where: \.exists) { tap(step) }
        }
        if !start.exists { dump(host, "reminders") }
        XCTAssertTrue(start.exists)
        host.typeText(Self.reminder)
        // The name iOS gives the icon of the expand button.
        tap(host.buttons["Go Up"].firstMatch)
        Thread.sleep(forTimeInterval: Self.expandTime)
        try save("1-keyboard")
    }

    /// iOS takes a new keyboard only through its own Settings screens.
    @MainActor
    private func allowFullAccess() {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launch()
        for name in ["General", "Keyboard", "Keyboards"] { open(name, in: settings) }
        if !row(Self.keyboardBundleName, in: settings).waitForExistence(timeout: Self.rowTimeout) {
            open("Add New Keyboard", in: settings)
            open(Self.keyboardBundleName, in: settings)
        }
        open(Self.keyboardBundleName, in: settings)
        let toggle = settings.switches["Allow Full Access"].firstMatch
        if !toggle.waitForExistence(timeout: Self.screenTimeout) { dump(settings, "settings-toggle") }
        guard toggle.value as? String == "0" else { return }
        toggle.switches.firstMatch.tap()
        let allow = settings.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: Self.screenTimeout) { allow.tap() }
    }

    @MainActor
    private func row(_ name: String, in settings: XCUIApplication) -> XCUIElement {
        settings.cells.containing(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    @MainActor
    private func open(_ name: String, in settings: XCUIApplication) {
        let cell = row(name, in: settings)
        for _ in 0..<Self.maxScrolls where !cell.waitForExistence(timeout: Self.rowTimeout) {
            settings.swipeUp()
        }
        if !cell.exists { dump(settings, "settings-\(name)") }
        cell.tap()
    }

    @MainActor
    private func save(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: folder.appendingPathComponent("\(name).png"))
    }

    /// What the screen held when a step did not find its element.
    @MainActor
    private func dump(_ app: XCUIApplication, _ name: String) {
        try? app.debugDescription.write(to: folder.appendingPathComponent("\(name).txt"), atomically: true, encoding: .utf8)
    }

    /// The keyboard's window refuses the scroll that a plain tap starts with.
    @MainActor
    private func tap(_ key: XCUIElement) {
        key.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }
}
