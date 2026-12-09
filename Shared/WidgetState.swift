import Foundation
import WidgetKit

/// What the widgets and controls show, shared by the app and the widget
/// extension through an app group. Only whether a walk is on and two
/// totals are kept here, never a location.
enum WidgetState {
    static let appGroup = "group.com.evukovac.walkaround"
    static let widgetKind = "WalkWidget"
    static let controlKind = "com.evukovac.walkaround.walk-control"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static var isWalking: Bool {
        get { defaults.bool(forKey: "isWalking") }
        set { defaults.set(newValue, forKey: "isWalking") }
    }

    /// Length of all walked streets, in meters.
    static var walkedMeters: Double {
        get { defaults.double(forKey: "walkedMeters") }
        set { defaults.set(newValue, forKey: "walkedMeters") }
    }

    static var completedStreets: Int {
        get { defaults.integer(forKey: "completedStreets") }
        set { defaults.set(newValue, forKey: "completedStreets") }
    }

    /// Asks the widgets and controls to read the state again.
    static func reload() {
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
    }
}
