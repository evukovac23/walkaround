import SwiftUI

/// Whether the app follows the system's light or dark mode or always
/// uses one of them. Saved in UserDefaults under `Appearance.storageKey`.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    static let storageKey = "appearance"

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The style to force on the app's windows.
    var interfaceStyle: UIUserInterfaceStyle {
        switch self {
        case .system: .unspecified
        case .light: .light
        case .dark: .dark
        }
    }

    /// Sets the style on the app's windows. `preferredColorScheme` does
    /// not switch open sheets back when returning to the system setting.
    @MainActor
    func apply() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows {
                guard self == .system else {
                    window.overrideUserInterfaceStyle = interfaceStyle
                    continue
                }
                // Going straight back to .unspecified does not redraw the
                // windows, so first switch to the system's current style
                // and then let the system take over again.
                window.overrideUserInterfaceStyle = scene.screen.traitCollection.userInterfaceStyle
                DispatchQueue.main.async {
                    window.overrideUserInterfaceStyle = .unspecified
                }
            }
        }
    }
}
