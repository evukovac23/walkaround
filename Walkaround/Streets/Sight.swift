import Foundation

/// A sight worth visiting, read from the map tiles' `poi` layer: a
/// castle or palace, museum, theatre, monument, cathedral or other
/// attraction. OpenStreetMap has no visitor numbers, so sights are chosen
/// by kind, not by popularity.
struct Sight: Codable, Hashable, Identifiable {
    let name: String
    /// The OpenMapTiles POI class, e.g. "castle", "museum".
    let kind: String
    let coordinate: Coordinate

    /// The name and rounded position, stable across tile updates.
    var id: String {
        String(format: "%@@%.4f,%.4f", name, coordinate.lat, coordinate.lon)
    }

    /// POI classes that count as sights.
    static let kinds: Set<String> = [
        "attraction", "castle", "museum", "theatre", "monument",
        "place_of_worship", "zoo", "aquarium",
    ]

    /// Places of worship count only when their name marks a landmark: a
    /// city has dozens of parish churches and chapels.
    static let landmarkWorship = [
        "katedral", "bazilik", "sinagog", "džamij",
        "cathedral", "basilica", "synagogue", "mosque",
    ]

    /// Whether a named POI of this class is a sight.
    static func isSight(kind: String, name: String) -> Bool {
        guard kinds.contains(kind), !name.isEmpty else { return false }
        if kind == "place_of_worship" {
            let name = name.lowercased()
            return landmarkWorship.contains { name.contains($0) }
        }
        return true
    }

    /// A sight counts as visited when a precise fix comes this close, in meters.
    static let visitDistance = 35.0

    /// SF Symbol for the kind of sight.
    var symbol: String {
        switch kind {
        case "castle": "building.columns.fill"
        case "museum": "building.columns"
        case "theatre": "theatermasks.fill"
        case "monument": "figure.stand"
        case "place_of_worship": "bell.fill"
        case "zoo", "aquarium": "pawprint.fill"
        default: "star.fill"
        }
    }

    /// Lower is shown first among sights at the same distance band.
    var importance: Int {
        switch kind {
        case "attraction", "castle": 0
        case "museum", "theatre", "zoo", "aquarium": 1
        case "place_of_worship", "monument": 2
        default: 3
        }
    }
}

/// A sight and whether it was visited.
struct SightProgress: Identifiable, Hashable {
    var id: String { sight.id }
    let sight: Sight
    let visitedAt: Date?
    /// Meters from the user's last known position.
    let distance: Double?

    /// Unvisited sights first: nearest first when the position is known,
    /// otherwise the most notable kinds first. Then visited ones, most
    /// recent first.
    static func isOrderedBefore(_ a: SightProgress, _ b: SightProgress) -> Bool {
        switch (a.visitedAt, b.visitedAt) {
        case (nil, .some): return true
        case (.some, nil): return false
        case let (.some(x), .some(y)) where x != y: return x > y
        default: break
        }
        if let da = a.distance, let db = b.distance, da != db { return da < db }
        if a.sight.importance != b.sight.importance { return a.sight.importance < b.sight.importance }
        return a.sight.name.localizedStandardCompare(b.sight.name) == .orderedAscending
    }
}
