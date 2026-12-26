import SwiftUI

/// The capsule buttons of the setup: one that leads on, and a quiet way out.
struct KeyboardSetupButtonStyle: ButtonStyle {
    enum Kind { case prominent, quiet }

    // MARK: - Constants

    private static let fontSize: CGFloat = 14
    private static let tracking: CGFloat = 2
    private static let minHeight: CGFloat = 48
    private static let border: CGFloat = 1.5
    private static let pressedOpacity: Double = 0.6

    let kind: Kind
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: Self.fontSize, weight: .black))
            .tracking(Self.tracking)
            .foregroundStyle(kind == .prominent ? .white : theme.onSurface)
            .frame(maxWidth: .infinity, minHeight: Self.minHeight)
            .background(kind == .prominent ? theme.primaryDim : .clear, in: Capsule())
            .overlay {
                if kind == .prominent {
                    Capsule().stroke(theme.onSurface, lineWidth: Self.border)
                }
            }
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? Self.pressedOpacity : 1)
    }
}
