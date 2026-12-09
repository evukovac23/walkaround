import AppIntents

/// Starts or stops a walk from a widget or control without opening the app.
///
/// As a `LiveActivityIntent` it runs in the app's own process (launched in
/// the background if needed), where location tracking lives, rather than in
/// the widget extension. Tapping a widget or control counts as using the
/// app, so "While Using" location access is enough to start a walk.
struct SetWalkingIntent: SetValueIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Start or Stop a Walk"
    static let description = IntentDescription("Starts recording a walk, or stops the one being recorded.")

    @Parameter(title: "Walking")
    var value: Bool

    init() {}

    init(value: Bool) {
        self.value = value
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        AppModel.shared.setWalking(value)
        #endif
        return .result()
    }
}
