import SwiftUI

/// Statistics about walked streets.
struct ProgressScreen: View {
    let model: AppModel

    @Environment(\.dismiss) private var dismiss
    @State private var summary: ProgressSummary?
    @State private var search = ""
    @State private var showsAllStreets = false
    @State private var neighbourhoods: NeighbourhoodSummary?
    @State private var awards: [Award] = []
    @State private var showsAllNeighbourhoods = false
    @State private var shownAward: Award?
    @State private var streetToReset: StreetProgress?
    @State private var sights: [SightProgress] = []
    @State private var showsAllSights = false

    /// Streets shown before the list is expanded.
    static let previewCount = 5

    var body: some View {
        NavigationStack {
            List {
                if let summary {
                    overview(summary)
                    if let neighbourhoods, search.isEmpty {
                        neighbourhoodList(neighbourhoods)
                    }
                    if search.isEmpty {
                        sightList()
                    }
                    streetList(summary)
                }
            }
            .navigationTitle("Your city")
            .searchable(text: $search, prompt: "Find a street")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear(perform: reload)
            .confirmationDialog("Reset \(streetToReset?.name ?? "")?",
                                isPresented: Binding(get: { streetToReset != nil },
                                                     set: { if !$0 { streetToReset = nil } }),
                                titleVisibility: .visible,
                                presenting: streetToReset) { street in
                Button("Reset Street", role: .destructive) {
                    model.resetStreet(named: street.name)
                    withAnimation { reload() }
                }
            } message: { _ in
                Text("The walked parts of this street are forgotten, for example after GPS drift filled it in. Other streets keep their progress.")
            }
            .fullScreenCover(item: $shownAward) { award in
                AwardPopup(award: award) { shownAward = nil }
                    .presentationBackground(.clear)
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

    private func reload() {
        summary = model.progressSummary()
        neighbourhoods = model.neighbourhoodSummary()
        awards = model.awards()
        sights = model.sightList()
    }

    @ViewBuilder
    private func sightList() -> some View {
        let visitedCount = sights.filter { $0.visitedAt != nil }.count
        let isCollapsed = !showsAllSights && sights.count > Self.previewCount
        let shown = isCollapsed ? Array(sights.prefix(Self.previewCount)) : sights
        Section {
            if sights.isEmpty {
                Text("Sights appear once the streets around them are downloaded.")
                    .foregroundStyle(.secondary)
            } else {
                HStack {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.orange)
                    Text("\(visitedCount) of \(sights.count) sights visited")
                        .font(.headline)
                }
            }
            ForEach(shown) { item in
                HStack(spacing: 12) {
                    Image(systemName: item.sight.symbol)
                        .foregroundStyle(item.visitedAt == nil ? Color.orange : Color.accentColor)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.sight.name)
                        if let visitedAt = item.visitedAt {
                            Text("Visited \(visitedAt.formatted(.dateTime.day().month().year()))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let distance = item.distance {
                            Text("\(Self.distance(distance.rounded())) away")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    if item.visitedAt != nil {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.tint)
                    }
                }
            }
            if sights.count > Self.previewCount {
                Button(isCollapsed ? "Show all \(sights.count) sights" : "Show fewer") {
                    withAnimation { showsAllSights.toggle() }
                }
            }
        } header: {
            Text("Sights")
        } footer: {
            Text("Castles and palaces, museums, theatres, monuments, cathedrals and other landmarks from OpenStreetMap. Walk within \(Int(Sight.visitDistance)) m of one to visit it. Nearest unvisited sights first.")
        }
    }

    @ViewBuilder
    private func neighbourhoodList(_ summary: NeighbourhoodSummary) -> some View {
        let started = summary.started
        let isCollapsed = !showsAllNeighbourhoods && started.count > Self.previewCount
        let shown = isCollapsed ? Array(started.prefix(Self.previewCount)) : started
        Section {
            if !awards.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 16) {
                        ForEach(awards) { award in
                            Button {
                                shownAward = award
                            } label: {
                                VStack(spacing: 6) {
                                    Medal(award: award)
                                        .frame(width: 72, height: 72)
                                    Text(award.name)
                                        .font(.caption)
                                        .lineLimit(1)
                                        .frame(maxWidth: 80)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
            ForEach(summary.cities.filter { $0.neighbourhoods.count >= 2 }) { city in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: "building.2.fill")
                            .foregroundStyle(.tint)
                        Text(city.name)
                            .font(.headline)
                        Spacer()
                        Text("\(city.completedCount) of \(city.neighbourhoods.count) neighbourhoods")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: Double(city.completedCount), total: Double(city.neighbourhoods.count))
                }
            }
            if started.isEmpty {
                Text("Walk a street to start on its neighbourhood.")
                    .foregroundStyle(.secondary)
            }
            ForEach(shown) { neighbourhood in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(neighbourhood.neighbourhood.name)
                        if let city = neighbourhood.neighbourhood.city {
                            Text(city)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if neighbourhood.isCompleted {
                            Image(systemName: "medal.fill")
                                .foregroundStyle(.tint)
                        }
                        Text("\(Int((neighbourhood.fraction * 100).rounded()))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    ProgressView(value: neighbourhood.fraction)
                    Text(neighbourhood.isFullyDownloaded
                         ? "\(neighbourhood.completedStreetCount) of \(neighbourhood.streetCount) streets completed"
                         : "\(neighbourhood.completedStreetCount) streets completed · finding the rest…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if started.count > Self.previewCount {
                Button(isCollapsed ? "Show all \(started.count) neighbourhoods" : "Show fewer") {
                    withAnimation { showsAllNeighbourhoods.toggle() }
                }
            }
        } header: {
            Text("Neighbourhoods")
        } footer: {
            Text("Complete every street in a neighbourhood to earn its medal, and every neighbourhood for the city's. Streets belong to the nearest neighbourhood on the map.")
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
                .swipeActions(edge: .leading) {
                    if street.fraction < 1 {
                        Button("Walked", systemImage: "checkmark") {
                            model.markStreetWalked(named: street.name)
                            withAnimation { reload() }
                        }
                        .tint(.accentColor)
                    }
                }
                .swipeActions {
                    if street.walkedLength > 0 {
                        Button("Reset") { streetToReset = street }
                            .tint(.red)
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
                Text("Closest to completion first. Completed streets are at the end of the list. Swipe right on a street you already walked to fill it in, or left to reset it.")
            }
        }
    }

    static func distance(_ meters: Double) -> String {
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
