import SwiftUI

/// A round icon button that floats over the map, the same height as
/// the large Start walk button. It has a solid background and a shadow
/// so it stands out from the map in light and dark mode.
struct MapButton: View {
    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    static let size: CGFloat = 50

    /// White in light mode; in dark mode a gray a step lighter than the
    /// dark map, so the buttons do not blend into it.
    static let fill = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark ? .systemGray3 : .white
    })

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: Self.size, height: Self.size)
                .background(Self.fill, in: Circle())
                .overlay(Circle().strokeBorder(Color(.separator), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.2), radius: 8, y: 3)
                .contentShape(Circle())
        }
        .buttonStyle(MapButtonStyle())
        .accessibilityLabel(accessibilityLabel)
    }
}

/// Shrinks the button slightly while it is pressed.
private struct MapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}
