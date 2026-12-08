import Foundation

/// A named place from the map tiles: a city, town, village or one of a
/// city's neighbourhoods. The tiles only give a point with a name, not
/// the place's outline.
struct Place: Codable, Hashable {
    let name: String
    /// The OpenMapTiles place class, e.g. "city", "suburb", "quarter".
    let kind: String
    let coordinate: Coordinate

    /// Place classes the app reads from the tiles.
    static let kinds: Set<String> = ["city", "town", "village", "hamlet", "suburb", "quarter"]
}

/// What the app reads from one map tile.
struct TileContents {
    var streets: [Street]
    var places: [Place]
    var sights: [Sight]
}

extension Street {
    /// The map tile this street was read from, decoded from its id.
    var tile: TileKey {
        TileKey(z: StreetTileClient.zoom, x: Int(id >> 38), y: Int((id >> 22) & 0xFFFF))
    }
}

extension TileKey {
    /// The eight tiles around this one.
    var neighbours: [TileKey] {
        var result: [TileKey] = []
        for dx in -1...1 {
            for dy in -1...1 where dx != 0 || dy != 0 {
                result.append(TileKey(z: z, x: x + dx, y: y + dy))
            }
        }
        return result
    }
}
