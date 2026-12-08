import Foundation

/// A named street, stored as one OpenStreetMap way.
/// A real-world street is often split into several ways; statistics
/// group them by name.
struct Street: Codable, Hashable, Identifiable {
    /// The OpenStreetMap way id.
    let id: Int64
    let name: String
    /// The OSM `highway` value, e.g. "residential".
    let kind: String
    let points: [Coordinate]

    /// Length in meters.
    var length: Double {
        zip(points, points.dropFirst()).reduce(0) { $0 + Geo.distance($1.0, $1.1) }
    }
}
