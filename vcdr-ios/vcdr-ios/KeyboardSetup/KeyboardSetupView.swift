import SwiftUI

/// Explains the two switches that START in the keyboard needs, before iOS shows its
/// own warning about Full Access. It always offers a way out: App Review guideline
/// 5.1.1(iv) does not let an app force a permission.
struct KeyboardSetupView: View {
    // MARK: - Constants

    private static let sectionSpacing: CGFloat = 20
    private static let titleSize: CGFloat = 36
    private static let titleTracking: CGFloat = -1
    private static let pagePadding: CGFloat = 24
    private static let topPadding: CGFloat = 36
    private static let noticePadding: CGFloat = 16
    private static let noticeRadius: CGFloat = 14
    private static let buttonSpacing: CGFloat = 4
    private static let maxWidth: CGFloat = 520

    let setup: KeyboardSetup
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    private var theme: Theme { Theme.current(for: colorScheme) }
    private var access: KeyboardAccess { setup.access ?? .keyboardOff }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Self.sectionSpacing) {
                Text(title)
                    .font(.system(size: Self.titleSize, weight: .black))
                    .tracking(Self.titleTracking)
                    .accessibilityAddTraits(.isHeader)
                Text(lead)
                if access == .ready {
                    useSteps
                } else {
                    switches
                    warningNotice
                    Text("In Settings: Apps › VCDR › Keyboards.")
                    Text("You can skip this. RECORD in VCDR works without the keyboard.")
                        .foregroundStyle(theme.onSurfaceVariant)
                }
            }
            .foregroundStyle(theme.onSurface)
            .frame(maxWidth: Self.maxWidth, alignment: .leading)
            .padding(.horizontal, Self.pagePadding)
            .padding(.top, Self.topPadding)
            .padding(.bottom, Self.sectionSpacing)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) { buttons }
        .background(theme.surfaceLowest)
        .environment(\.theme, theme)
    }

    // MARK: - Text

    private var title: String {
        switch access {
        case .keyboardOff: "DICTATE IN ANY APP"
        case .fullAccessOff: "ONE SWITCH LEFT"
        case .ready: "KEYBOARD READY"
        }
    }

    private var lead: String {
        switch access {
        case .keyboardOff: "The VCDR keyboard puts START in every app. Turn on two switches in Settings."
        case .fullAccessOff: "The keyboard types now. START needs Full Access."
        case .ready: "In any app:"
        }
    }

    // MARK: - Steps

    private var switches: some View {
        VStack(spacing: 0) {
            KeyboardSetupStep(
                number: 1,
                title: "VCDR keyboard",
                detail: access == .keyboardOff ? "Off" : "On",
                isDone: access != .keyboardOff
            )
            KeyboardSetupStep(
                number: 2,
                title: "Allow Full Access",
                detail: "Lets START reach the VCDR app, which records"
            )
        }
    }

    private var useSteps: some View {
        VStack(spacing: 0) {
            KeyboardSetupStep(number: 1, title: "Tap a text field")
            KeyboardSetupStep(number: 2, title: "Touch and hold \(Image(systemName: "globe")), then choose VCDR")
            KeyboardSetupStep(
                number: 3,
                title: "Tap START and speak",
                detail: "VCDR can open for a moment, then bring you back"
            )
        }
    }

    /// The promise repeats the privacy policy. Change both together.
    private var warningNotice: some View {
        Text("**iOS will show a warning.** It says that a keyboard with Full Access can send what you type to its developer. VCDR does not record what you type with its keys, and sends nothing from your typing.")
            .font(.subheadline)
            .padding(Self.noticePadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: Self.noticeRadius))
    }

    // MARK: - Buttons

    private var buttons: some View {
        VStack(spacing: Self.buttonSpacing) {
            if access == .ready {
                Button("DONE") { dismiss() }
                    .buttonStyle(KeyboardSetupButtonStyle(kind: .prominent))
            } else {
                Button("OPEN SETTINGS", action: openSettings)
                    .buttonStyle(KeyboardSetupButtonStyle(kind: .prominent))
                Button("NOT NOW") { dismiss() }
                    .buttonStyle(KeyboardSetupButtonStyle(kind: .quiet))
            }
        }
        .frame(maxWidth: Self.maxWidth)
        .padding(.horizontal, Self.pagePadding)
        .padding(.vertical, Self.noticePadding)
        .frame(maxWidth: .infinity)
        .background(theme.surfaceLowest)
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        setup.willOpenSettings()
        openURL(url)
    }
}
