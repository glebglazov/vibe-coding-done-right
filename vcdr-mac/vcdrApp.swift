import OSLog
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Stored reference to SwiftUI's `openWindow` action, captured from a view.
    /// This lets the delegate open SwiftUI-managed windows (including recreating
    /// them after the user closes them and the NSWindow is destroyed).
    var openMainWindow: (@MainActor () -> Void)?

    /// Ends the Capture Session before the app quits, so the run's words
    /// reach History. Set once the dependencies exist.
    var endCaptureForTermination: (@MainActor () async -> Void)?

    /// Delay to allow SwiftUI to finish creating Window scenes on launch
    /// before we attempt to show them via NSWindow APIs.
    private static let sceneCreationGracePeriod: Duration = .milliseconds(300)
    /// How long a quit waits for the run's words to reach History. A model
    /// that is not ready yet must not keep the app from quitting, or a newer
    /// VCDR from starting.
    static let terminationHandOffTimeLimit: Duration = .seconds(10)

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in
            try? await Task.sleep(for: Self.sceneCreationGracePeriod)
            showMainWindow()
        }
    }

    /// A quit, also the one a newer VCDR asks for, first lets the Capture
    /// Session put the run's words in History, for at most
    /// `terminationHandOffTimeLimit`.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let endCaptureForTermination else { return .terminateNow }
        let reply = TerminationReply(to: sender)
        Task { @MainActor in
            await endCaptureForTermination()
            reply.send()
        }
        Task { @MainActor in
            try? await Task.sleep(for: Self.terminationHandOffTimeLimit)
            guard !reply.isSent else { return }
            Logger.app.warning("Quit did not wait longer for the recording to be saved")
            reply.send()
        }
        return .terminateLater
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showMainWindow()
        }
        return true
    }

    /// Shows the main VCDR window. Tries NSWindow lookup first (fast, no side effects),
    /// falls back to the stored SwiftUI `openWindow` action to recreate a destroyed window.
    @MainActor
    private func showMainWindow() {
        // First try to find an existing NSWindow created by SwiftUI's Window("VCDR") scene
        if let window = NSApp.windows.first(where: { $0.title == "VCDR" }) {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        // Window was closed and destroyed by SwiftUI — use the stored openWindow action
        if let openMainWindow {
            openMainWindow()
            NSApp.activate(ignoringOtherApps: true)
        } else {
            Logger.app.warning("Cannot open main window: no openWindow action captured yet")
        }
    }
}

/// The answer to one `applicationShouldTerminate`, sent once.
@MainActor
private final class TerminationReply {
    private let application: NSApplication
    private(set) var isSent = false

    init(to application: NSApplication) {
        self.application = application
    }

    func send() {
        guard !isSent else { return }
        isSent = true
        application.reply(toApplicationShouldTerminate: true)
    }
}

/// Starts VCDR as the only VCDR process, or the app that hosts the unit tests,
/// which leaves the running VCDR and its files alone.
@main
enum VCDRLaunch {
    /// What Xcode sets in the environment of the app it hosts tests in. Any one
    /// of them is enough: a test host taken for VCDR would ask the VCDR the
    /// person runs to quit.
    private static let testHostEnvironmentKeys = [
        "XCTestBundlePath", "XCTestConfigurationFilePath", "XCTestSessionIdentifier",
    ]

    private static var isTestHost: Bool {
        let environment = ProcessInfo.processInfo.environment
        return testHostEnvironmentKeys.contains { environment[$0] != nil }
    }

    static func main() {
        if isTestHost {
            #if DEBUG
            LogBuffer.redirectForTestHost(
                to: FileManager.default.temporaryDirectory
                    .appendingPathComponent("vcdr-test-host-logs-\(UUID().uuidString)")
            )
            #endif
            TestHostApp.main()
            return
        }
        switch InstanceHandOver.claim(
            lockURL: InstanceLock.defaultURL,
            askToQuit: InstanceHandOver.askOtherInstancesToQuit,
            forceToQuit: InstanceHandOver.forceOtherInstancesToQuit
        ) {
        case .held(let lock):
            withExtendedLifetime(lock) {
                vcdrApp.main()
            }
        case .lockUnavailable:
            vcdrApp.main()
        case .refused:
            Logger.app.error("Another VCDR did not quit; this one quits instead")
            explainRefusal()
        }
    }

    private static func explainRefusal() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Another VCDR is still running"
        alert.informativeText = "It did not quit when asked. Quit it in Activity Monitor, then open VCDR again."
        NSApplication.shared.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}

/// The app the unit tests run in: no dependencies, so no hotkey, no model
/// and no recording of its own.
private struct TestHostApp: App {
    var body: some Scene {
        Settings { EmptyView() }
    }
}

struct vcdrApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var dependencies = AppDependencies()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(dependencies: dependencies)
        } label: {
            MenuBarLabel(
                iconName: dependencies.session.status.menuBarIcon,
                phase: dependencies.session.status.phase,
                session: dependencies.session,
                appDelegate: appDelegate
            )
        }

        Window("VCDR", id: "main") {
            MainWindowView(dependencies: dependencies)
                .task {
                    await dependencies.initialize()
                }
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 650, height: 450)
    }
}

/// The menu bar icon and optional style label. Because label views are created eagerly
/// (they must render the icon), this is used to capture SwiftUI's `openWindow` action
/// and the Capture Session and hand them to the AppDelegate, so it can open windows
/// from non-view contexts (dock clicks, launch) and end the session on a quit.
private struct MenuBarLabel: View {
    let iconName: String
    let phase: CaptureSession.Status.Phase
    let session: CaptureSession
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    private var image: Image {
        switch phase {
        case .idle, .preparingToRecord:
            Image("MenuBarCassette").renderingMode(.template)
        case .recording:
            Image("MenuBarCassetteRecording").renderingMode(.original)
        case .transcribing, .executing:
            Image("MenuBarCassetteProcessing").renderingMode(.template)
        case .awaitingPreview, .error:
            Image(systemName: iconName)
        }
    }

    var body: some View {
        image
            .accessibilityLabel("VCDR")
            .onAppear {
                appDelegate.openMainWindow = { [openWindow] in
                    openWindow(id: "main")
                }
                appDelegate.endCaptureForTermination = { [session] in
                    await session.endForTermination()
                }
            }
    }
}
