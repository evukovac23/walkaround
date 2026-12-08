import SwiftUI

/// Statistics about walked streets, plus privacy info and data deletion.
struct ProgressScreen: View {
    let model: AppModel

    @Environment(\.dismiss) private var dismiss
    @State private var summary: ProgressSummary?
    @State private var search = ""
    @State private var showsAllStreets = false

    /// Streets shown before the list is expanded.
    static let previewCount = 5
    @State private var confirmDeleteProgress = false
    @State private var confirmDeleteAll = false

    var body: some View {
        NavigationStack {
            List {
                if let summary {
                    overview(summary)
                    streetList(summary)
                }
                privacySection
                dataSection
            }
            .navigationTitle("Your city")
            .searchable(text: $search, prompt: "Find a street")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { summary = model.progressSummary() }
            .confirmationDialog("Delete walked streets?", isPresented: $confirmDeleteProgress,
                                titleVisibility: .visible) {
                Button("Delete walked streets", role: .destructive) {
                    model.deleteProgress()
                    summary = model.progressSummary()
                }
            } message: {
                Text("All streets will be empty again. Downloaded streets are kept. This cannot be undone.")
            }
            .confirmationDialog("Delete all data?", isPresented: $confirmDeleteAll,
                                titleVisibility: .visible) {
                Button("Delete all data", role: .destructive) {
                    model.deleteAllData()
                    summary = model.progressSummary()
                }
            } message: {
                Text("Your walked streets and all downloaded streets will be removed from this iPhone. This cannot be undone.")
            }
        }
    }

    private func overview(_ summary: ProgressSummary) -> some View {
        Section {
            HStack(spacing: 20) {
                ProgressRing(fraction: summary.fraction)
                    .frame(width: 88, height: 88)
                VStack(alignment: .leading, spacing: 6) {
                    Text("\(Self.distance(summary.walkedLength)) of \(Self.distance(summary.totalLength))")
                        .font(.headline)
                    Text("\(summary.startedCount) streets started")
                    Text("\(summary.completedCount) streets completed")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(.vertical, 8)
        } footer: {
            Text("Counts all streets downloaded to this iPhone. A street is completed at \(Int(ProgressSummary.completedFraction * 100))%.")
        }
    }

    @ViewBuilder
    private func streetList(_ summary: ProgressSummary) -> some View {
        let matching = search.isEmpty
            ? summary.streets
            : summary.streets.filter { $0.name.localizedCaseInsensitiveContains(search) }
        let isCollapsed = search.isEmpty && !showsAllStreets && matching.count > Self.previewCount
        let streets = isCollapsed ? Array(matching.prefix(Self.previewCount)) : matching
        Section {
            if streets.isEmpty {
                Text(summary.streets.isEmpty ? "Start a walk to download the streets around you." : "No matching streets.")
                    .foregroundStyle(.secondary)
            }
            ForEach(streets) { street in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(street.name)
                        Spacer()
                        if street.isCompleted {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.tint)
                        }
                        Text("\(Int((street.fraction * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: street.fraction)
                    if let completedAt = street.completedAt {
                        Text("Completed \(completedAt.formatted(.dateTime.day().month().year()))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if search.isEmpty && matching.count > Self.previewCount {
                Button(isCollapsed ? "Show all \(matching.count) streets" : "Show fewer") {
                    withAnimation { showsAllStreets.toggle() }
                }
            }
        } header: {
            Text("Streets")
        } footer: {
            if isCollapsed {
                Text("Closest to completion first. Completed streets are at the end of the list.")
            }
        }
    }

    private var privacySection: some View {
        Section("Privacy") {
            Label("No account, no login, no analytics.", systemImage: "person.crop.circle.badge.xmark")
            Label("Your walks are stored only on this iPhone. The GPS track itself is never saved, only which parts of streets you walked and the day each street was completed.",
                  systemImage: "iphone")
            Label("Streets are read from the same OpenFreeMap map tiles that draw the map. No other service is contacted.",
                  systemImage: "map")
            Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                Label("Map data © OpenStreetMap contributors", systemImage: "info.circle")
            }
        }
    }

    private var dataSection: some View {
        Section("Your data") {
            Button("Delete walked streets", role: .destructive) { confirmDeleteProgress = true }
            Button("Delete all data", role: .destructive) { confirmDeleteAll = true }
        }
    }

    private static func distance(_ meters: Double) -> String {
        Measurement(value: meters, unit: UnitLength.meters)
            .formatted(.measurement(width: .abbreviated, usage: .road, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }
}

private struct ProgressRing: View {
    let fraction: Double

    var body: some View {
        ZStack {
            Circle()
                .stroke(.quaternary, lineWidth: 10)
            Circle()
                .trim(from: 0, to: fraction)
                .stroke(.tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text(fraction.formatted(.percent.precision(.fractionLength(fraction < 0.1 ? 1 : 0))))
                .font(.headline.monospacedDigit())
        }
    }
}
