import AppIntents
import SwiftUI
import WidgetKit

@main
struct WalkaroundWidgets: WidgetBundle {
    var body: some Widget {
        WalkWidget()
        if #available(iOS 18.0, *) {
            WalkControl()
        }
    }
}

// MARK: - Widget

struct WalkEntry: TimelineEntry {
    let date: Date
    let isWalking: Bool
    let walkedMeters: Double
    let completedStreets: Int

    static func current() -> WalkEntry {
        WalkEntry(date: .now, isWalking: WidgetState.isWalking,
                  walkedMeters: WidgetState.walkedMeters,
                  completedStreets: WidgetState.completedStreets)
    }
}

struct WalkProvider: TimelineProvider {
    func placeholder(in context: Context) -> WalkEntry {
        WalkEntry(date: .now, isWalking: false, walkedMeters: 12_400, completedStreets: 18)
    }

    func getSnapshot(in context: Context, completion: @escaping (WalkEntry) -> Void) {
        completion(context.isPreview ? placeholder(in: context) : .current())
    }

    /// The app reloads the widget whenever something changes, so one entry is enough.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WalkEntry>) -> Void) {
        completion(Timeline(entries: [.current()], policy: .never))
    }
}

/// On the Home Screen: distance walked and a start/stop button.
/// On the Lock Screen: a shortcut that opens the app and shows whether a walk is on.
struct WalkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetState.widgetKind, provider: WalkProvider()) { entry in
            WalkWidgetView(entry: entry)
        }
        .configurationDisplayName("Walk")
        .description("See your progress and start or stop a walk.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct WalkWidgetView: View {
    let entry: WalkEntry

    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            // iPhone Lock Screen widgets are not interactive: a tap always opens
            // the app. Starting a walk without opening it is WalkControl's job.
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "figure.walk")
                        .font(.title3.weight(.semibold))
                    if entry.isWalking {
                        Image(systemName: "record.circle")
                            .font(.caption2)
                    }
                }
            }
            .widgetAccentable()
            .accessibilityLabel(entry.isWalking ? "Walkaround, walking" : "Open Walkaround")
            .containerBackground(.clear, for: .widget)
        default:
            homeScreen
        }
    }

    private var homeScreen: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "figure.walk")
                Text("Walkaround")
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.tint)

            Spacer(minLength: 0)

            Text(Measurement(value: entry.walkedMeters, unit: UnitLength.meters),
                 format: .measurement(width: .abbreviated, usage: .road,
                                      numberFormatStyle: .number.precision(.fractionLength(0...1))))
                .font(.title2.weight(.bold))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            Text("^[\(entry.completedStreets) street](inflect: true) completed")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer(minLength: 0)

            Button(intent: SetWalkingIntent(value: !entry.isWalking)) {
                Label(entry.isWalking ? "Stop" : "Start walk",
                      systemImage: entry.isWalking ? "stop.fill" : "figure.walk")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
            }
            .tint(entry.isWalking ? .red : Self.accent)
        }
        .tint(Self.accent)
        .containerBackground(.fill.tertiary, for: .widget)
    }

    /// The app's green; widgets do not pick up the app's accent color on their own.
    private static let accent = Color("AccentColor")
}

// MARK: - Control

/// A toggle for the Lock Screen's bottom corners and Control Center.
@available(iOS 18.0, *)
struct WalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetState.controlKind, provider: WalkControlValue()) { isWalking in
            ControlWidgetToggle("Walk", isOn: isWalking, action: SetWalkingIntent()) { isOn in
                Label(isOn ? "Walking" : "Start walk", systemImage: "figure.walk")
            }
            .tint(.green)
        }
        .displayName("Walk")
        .description("Start or stop a walk without opening the app.")
    }
}

@available(iOS 18.0, *)
struct WalkControlValue: ControlValueProvider {
    var previewValue: Bool { false }

    func currentValue() async throws -> Bool {
        WidgetState.isWalking
    }
}

#Preview(as: .systemSmall) {
    WalkWidget()
} timeline: {
    WalkEntry(date: .now, isWalking: false, walkedMeters: 12_400, completedStreets: 18)
    WalkEntry(date: .now, isWalking: true, walkedMeters: 12_400, completedStreets: 18)
}
