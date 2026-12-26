import SwiftUI

/// The reminder on the main screen while the keyboard cannot dictate.
struct KeyboardSetupCard: View {
    // MARK: - Constants

    private static let spacing: CGFloat = 4
    private static let padding: CGFloat = 16
    private static let radius: CGFloat = 18
    private static let border: CGFloat = 1.5
    private static let actionSize: CGFloat = 12
    private static let actionTracking: CGFloat = 1.5
    private static let actionTopPadding: CGFloat = 6
    private static let closeSize: CGFloat = 44
    private static let closeIconSize: CGFloat = 16
    private static let maxWidth: CGFloat = 480
    /// The card shares the screen with RECORD. The sheet it opens has no limit.
    private static let largestText: DynamicTypeSize = .accessibility1

    let access: KeyboardAccess
    let onOpen: () -> Void
    let onClose: () -> Void
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: Self.spacing) {
                Text("Dictate in any app").font(.headline)
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(theme.onSurfaceVariant)
                Text("FINISH SETUP ›")
                    .font(.system(size: Self.actionSize, weight: .black))
                    .tracking(Self.actionTracking)
                    .foregroundStyle(theme.primary)
                    .padding(.top, Self.actionTopPadding)
            }
            .multilineTextAlignment(.leading)
            .foregroundStyle(theme.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Self.padding)
            .padding(.trailing, Self.closeSize - Self.padding)
            .background(theme.surfaceContainer, in: RoundedRectangle(cornerRadius: Self.radius))
            .overlay(RoundedRectangle(cornerRadius: Self.radius).stroke(theme.onSurface, lineWidth: Self.border))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: Self.closeIconSize))
                    .foregroundStyle(theme.onSurfaceVariant)
                    .frame(width: Self.closeSize, height: Self.closeSize)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Close")
        }
        .dynamicTypeSize(...Self.largestText)
        .frame(maxWidth: Self.maxWidth)
    }

    private var detail: String {
        access == .keyboardOff
            ? "Turn on the VCDR keyboard and Full Access."
            : "Allow Full Access for the VCDR keyboard."
    }
}
