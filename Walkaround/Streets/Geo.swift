import Foundation

/// A WGS84 coordinate. Kept independent of CoreLocation so the street
/// logic can be used and tested without it.
struct Coordinate: Codable, Hashable {
    var lat: Double
    var lon: Double
}

/// Small-area geometry helpers. Distances use an equirectangular
/// approximation, which is accurate to well under a meter at street scale.
enum Geo {
    static let metersPerDegreeLat = 111_320.0

    static func metersPerDegreeLon(atLatitude lat: Double) -> Double {
        metersPerDegreeLat * cos(lat * .pi / 180)
    }

    /// Distance in meters between two coordinates.
    static func distance(_ a: Coordinate, _ b: Coordinate) -> Double {
        let midLat = (a.lat + b.lat) / 2
        let dx = (b.lon - a.lon) * metersPerDegreeLon(atLatitude: midLat)
        let dy = (b.lat - a.lat) * metersPerDegreeLat
        return (dx * dx + dy * dy).squareRoot()
    }

    /// Shortest distance in meters from `p` to the segment `a`–`b`.
    static func distance(from p: Coordinate, toSegment a: Coordinate, _ b: Coordinate) -> Double {
        let kx = metersPerDegreeLon(atLatitude: p.lat)
        let ky = metersPerDegreeLat
        let ax = (a.lon - p.lon) * kx, ay = (a.lat - p.lat) * ky
        let bx = (b.lon - p.lon) * kx, by = (b.lat - p.lat) * ky
        let dx = bx - ax, dy = by - ay
        let lengthSquared = dx * dx + dy * dy
        var t = 0.0
        if lengthSquared > 0 {
            t = max(0, min(1, -(ax * dx + ay * dy) / lengthSquared))
        }
        let cx = ax + t * dx, cy = ay + t * dy
        return (cx * cx + cy * cy).squareRoot()
    }

    /// Point at fraction `t` (0...1) along the segment `a`–`b`.
    static func interpolate(_ a: Coordinate, _ b: Coordinate, _ t: Double) -> Coordinate {
        Coordinate(lat: a.lat + (b.lat - a.lat) * t, lon: a.lon + (b.lon - a.lon) * t)
    }
}

/// A latitude/longitude rectangle.
struct BoundingBox: Codable, Hashable {
    var south: Double
    var west: Double
    var north: Double
    var east: Double

    /// A box extending `radius` meters from `center` in each direction.
    static func around(_ center: Coordinate, radius: Double) -> BoundingBox {
        let dLat = radius / Geo.metersPerDegreeLat
        let dLon = radius / Geo.metersPerDegreeLon(atLatitude: center.lat)
        return BoundingBox(south: center.lat - dLat, west: center.lon - dLon,
                           north: center.lat + dLat, east: center.lon + dLon)
    }

    var center: Coordinate {
        Coordinate(lat: (south + north) / 2, lon: (west + east) / 2)
    }

    func contains(_ c: Coordinate) -> Bool {
        c.lat >= south && c.lat <= north && c.lon >= west && c.lon <= east
    }

    /// The box shrunk by `meters` on every side (may become empty).
    func inset(by meters: Double) -> BoundingBox {
        let dLat = meters / Geo.metersPerDegreeLat
        let dLon = meters / Geo.metersPerDegreeLon(atLatitude: center.lat)
        return BoundingBox(south: south + dLat, west: west + dLon,
                           north: north - dLat, east: east - dLon)
    }
}
