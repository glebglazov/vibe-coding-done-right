import SwiftUI

/// What the dictation area shows while Full Access is off. Dictation reaches the
/// app through the App Group, and iOS opens the App Group to a keyboard only with
/// Full Access, so the dictation controls would do nothing. The key rows and the
/// globe key stay: App Review guideline 4.4.1 wants a keyboard that types without
/// Full Access.
struct FullAccessRequest: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Allow Full Access to dictate")
                .font(.footnote.weight(.semibold))
            Text("Settings › General › Keyboard › Keyboards › VCDR")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .accessibilityElement(children: .combine)
    }
}
