import SwiftUI

/// What the dictation area shows while Full Access is off. Dictation reaches the
/// app through the App Group, and iOS opens the App Group to a keyboard only with
/// Full Access, so the dictation controls would do nothing. The key rows and the
/// globe key stay: App Review guideline 4.4.1 wants a keyboard that types without
/// Full Access. The text sends the user to the app, whose Keyboard Setup has the
/// reason and the way to Settings. It is not a button: iOS can refuse to open a link
/// from a keyboard without Full Access.
struct FullAccessRequest: View {
    private static let lineSpacing: CGFloat = 2
    private static let minimumTextScale: CGFloat = 0.8

    var body: some View {
        VStack(alignment: .leading, spacing: Self.lineSpacing) {
            Text("Allow Full Access to dictate")
                .font(.footnote.weight(.semibold))
            Text("Open the VCDR app to finish the setup")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(Self.minimumTextScale)
        .accessibilityElement(children: .combine)
    }
}
