import Foundation

/// How much of one named street has been walked. OSM often splits a
/// street into several ways; they are combined here by name.
struct StreetProgress: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let totalLength: Double
    let walkedLength: Double

    var fraction: Double {
        totalLength > 0 ? min(1, walkedLength / totalLength) : 0
    }

    var isCompleted: Bool {
        fraction >= ProgressSummary.completedFraction
    }
}

/// Totals over all downloaded streets.
struct ProgressSummary {
    /// A street counts as completed at this fraction, since GPS rarely
    /// reaches the very ends of a street.
    static let completedFraction = 0.9

    let streets: [StreetProgress]

    var totalLength: Double { streets.reduce(0) { $0 + $1.totalLength } }
    var walkedLength: Double { streets.reduce(0) { $0 + $1.walkedLength } }
    var fraction: Double { totalLength > 0 ? walkedLength / totalLength : 0 }
    var startedCount: Int { streets.filter { $0.walkedLength > 0 }.count }
    var completedCount: Int { streets.filter(\.isCompleted).count }

    init(streets: [Int64: Street], matcher: StreetMatcher) {
        var totals: [String: (total: Double, walked: Double)] = [:]
        for (streetID, indices) in matcher.chunkIndicesByStreet {
            guard let name = streets[streetID]?.name else { continue }
            var entry = totals[name] ?? (0, 0)
            for index in indices {
                let length = matcher.chunks[index].length
                entry.total += length
                if matcher.walkedChunks.contains(index) {
                    entry.walked += length
                }
            }
            totals[name] = entry
        }
        self.streets = totals
            .map { StreetProgress(name: $0.key, totalLength: $0.value.total, walkedLength: $0.value.walked) }
            .sorted { ($0.fraction, $1.name) > ($1.fraction, $0.name) }
    }
}
