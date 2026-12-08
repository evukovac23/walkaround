import Foundation

/// How much of one named street has been walked. OSM often splits a
/// street into several ways; they are combined here by name.
struct StreetProgress: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let totalLength: Double
    let walkedLength: Double
    /// When the street was completed, if it is.
    var completedAt: Date?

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

    /// - Parameter completedAt: when each completed street was completed.
    init(streets: [Int64: Street], matcher: StreetMatcher, completedAt: [String: Date] = [:]) {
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
            .map { name, entry in
                var street = StreetProgress(name: name, totalLength: entry.total, walkedLength: entry.walked)
                if street.isCompleted { street.completedAt = completedAt[name] }
                return street
            }
            .sorted(by: Self.isOrderedBefore)
    }

    /// Started streets closest to completion first, then untouched
    /// streets by name, then completed streets, most recent first.
    static func isOrderedBefore(_ a: StreetProgress, _ b: StreetProgress) -> Bool {
        func group(_ street: StreetProgress) -> Int {
            street.isCompleted ? 2 : (street.walkedLength > 0 ? 0 : 1)
        }
        let (groupA, groupB) = (group(a), group(b))
        if groupA != groupB { return groupA < groupB }
        switch groupA {
        case 0 where a.fraction != b.fraction:
            return a.fraction > b.fraction
        case 2 where a.completedAt != b.completedAt:
            return (a.completedAt ?? .distantPast) > (b.completedAt ?? .distantPast)
        default:
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}
