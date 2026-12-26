import SwiftUI

/// One numbered line of the setup. A finished step shows a check mark in place of its number.
struct KeyboardSetupStep: View {
    // MARK: - Constants

    private static let spacing: CGFloat = 14
    private static let textSpacing: CGFloat = 2
    private static let verticalPadding: CGFloat = 12
    private static let markSize: CGFloat = 30
    private static let markFontSize: CGFloat = 15
    private static let markBorder: CGFloat = 1.5

    let number: Int
    let title: LocalizedStringKey
    var detail: String?
    var isDone = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: Self.spacing) {
                mark
                VStack(alignment: .leading, spacing: Self.textSpacing) {
                    Text(title).font(.headline)
                    if let detail {
                        Text(detail)
                            .font(.subheadline)
                            .foregroundStyle(theme.onSurfaceVariant)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, Self.verticalPadding)
        }
        .accessibilityElement(children: .combine)
    }

    private var mark: some View {
        ZStack {
            Circle().fill(isDone ? theme.onSurface : .clear)
            Circle().stroke(theme.onSurface, lineWidth: Self.markBorder)
            if isDone {
                Image(systemName: "checkmark")
                    .foregroundStyle(theme.surfaceLowest)
                    .accessibilityLabel("Done")
            } else {
                Text("\(number)")
            }
        }
        .font(.system(size: Self.markFontSize, weight: .bold))
        .frame(width: Self.markSize, height: Self.markSize)
    }
}
