import SwiftUI

/// A square icon button that floats over the map, the same height as
/// the large Start walk button. Uses Liquid Glass where available.
struct MapButton: View {
    let systemImage: String
    let accessibilityLabel: String
    let action: () -> Void

    static let size: CGFloat = 50

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(.tint)
                .frame(width: Self.size, height: Self.size)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .modifier(MapButtonBackground())
        .accessibilityLabel(accessibilityLabel)
    }
}

private struct MapButtonBackground: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: MapButton.size / 2, style: .continuous)

    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.glassEffect(.regular.interactive(), in: shape)
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.separator.opacity(0.5), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
        }
    }
}
