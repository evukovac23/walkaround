import Foundation

/// Reads named streets and places from OpenFreeMap vector tiles: the same tiles the
/// map draws, so no other service learns where the user is.
@MainActor
final class StreetTileClient {
    enum Failure: LocalizedError {
        case badStatus(Int)
        case noTileURL

        var errorDescription: String? {
            switch self {
            case .badStatus(let code): "The map server answered with status \(code)."
            case .noTileURL: "The map server did not say where its tiles are."
            }
        }
    }

    /// Streets are read from tiles at this zoom (about 1.7 km wide at 45°).
    /// It is the highest zoom OpenFreeMap serves, with full street detail.
    nonisolated static let zoom = 14

    /// Road classes (OpenMapTiles schema) that count as streets to walk.
    /// "minor" covers residential, unclassified and living streets.
    nonisolated static let streetClasses: Set<String> = ["primary", "secondary", "tertiary", "minor"]
    /// Pedestrian streets have class "path" in OpenMapTiles.
    nonisolated static let pathSubclasses: Set<String> = ["pedestrian"]

    private static let tileJSONURL = URL(string: "https://tiles.openfreemap.org/planet")!

    private let session = URLSession(configuration: .ephemeral)
    /// Tile URL template from the TileJSON, e.g. ".../planet/<version>/{z}/{x}/{y}.pbf".
    /// It changes when OpenFreeMap publishes new data.
    private var tileURLTemplate: String?

    func fetchTile(_ tile: TileKey) async throws -> TileContents {
        do {
            return try await fetchTile(tile, template: try await currentTemplate())
        } catch Failure.badStatus(let code) where code == 404 {
            // The data version may have changed: ask for the current one again.
            tileURLTemplate = nil
            return try await fetchTile(tile, template: try await currentTemplate())
        }
    }

    private func fetchTile(_ tile: TileKey, template: String) async throws -> TileContents {
        let path = template
            .replacingOccurrences(of: "{z}", with: String(tile.z))
            .replacingOccurrences(of: "{x}", with: String(tile.x))
            .replacingOccurrences(of: "{y}", with: String(tile.y))
        guard let url = URL(string: path) else { throw Failure.noTileURL }
        let data = try await get(url)
        return TileContents(streets: try Self.streets(fromTileData: data, tile: tile),
                            places: try Self.places(fromTileData: data, tile: tile),
                            sights: try Self.sights(fromTileData: data, tile: tile))
    }

    private func currentTemplate() async throws -> String {
        if let tileURLTemplate { return tileURLTemplate }
        struct TileJSON: Decodable { let tiles: [String] }
        let tileJSON = try JSONDecoder().decode(TileJSON.self, from: try await get(Self.tileJSONURL))
        guard let template = tileJSON.tiles.first else { throw Failure.noTileURL }
        tileURLTemplate = template
        return template
    }

    private func get(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = 30
        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw Failure.badStatus(http.statusCode)
        }
        return data
    }

    /// Extracts streets from a tile. Lines are clipped to the tile's edges,
    /// so streets crossing into a neighboring tile are not counted twice.
    nonisolated static func streets(fromTileData data: Data, tile: TileKey) throws -> [Street] {
        let layers = try VectorTile.decode(data, layers: ["transportation_name"])
        var streets: [Street] = []
        for layer in layers {
            let extent = Double(layer.extent)
            for (featureIndex, feature) in layer.features.enumerated() {
                guard let name = feature.properties["name"], !name.isEmpty,
                      let kind = streetKind(feature.properties)
                else { continue }
                let pieces = feature.lines.flatMap { clip($0, to: extent) }
                for (pieceIndex, piece) in pieces.enumerated() where pieceIndex < 256 {
                    streets.append(Street(
                        id: streetID(tile: tile, feature: featureIndex, piece: pieceIndex),
                        name: name,
                        kind: kind,
                        points: piece.map { tile.coordinate(tileX: $0.x, tileY: $0.y, extent: extent) }
                    ))
                }
            }
        }
        return streets
    }

    /// Extracts the named places whose point lies inside the tile. Tiles
    /// repeat places from just beyond their edges; those are skipped so
    /// each place comes from one tile only.
    nonisolated static func places(fromTileData data: Data, tile: TileKey) throws -> [Place] {
        var places: [Place] = []
        for layer in try VectorTile.decode(data, layers: ["place"]) {
            let extent = Double(layer.extent)
            for feature in layer.features {
                guard let name = feature.properties["name"], !name.isEmpty,
                      let kind = feature.properties["class"], Place.kinds.contains(kind)
                else { continue }
                for point in feature.points
                where point.x >= 0 && point.y >= 0 && point.x < extent && point.y < extent {
                    places.append(Place(name: name, kind: kind,
                                        coordinate: tile.coordinate(tileX: point.x, tileY: point.y, extent: extent)))
                }
            }
        }
        return places
    }

    /// Extracts the named sights whose point lies inside the tile.
    nonisolated static func sights(fromTileData data: Data, tile: TileKey) throws -> [Sight] {
        var sights: [Sight] = []
        for layer in try VectorTile.decode(data, layers: ["poi"]) {
            let extent = Double(layer.extent)
            for feature in layer.features {
                guard let name = feature.properties["name"],
                      let kind = feature.properties["class"],
                      Sight.isSight(kind: kind, name: name)
                else { continue }
                for point in feature.points
                where point.x >= 0 && point.y >= 0 && point.x < extent && point.y < extent {
                    sights.append(Sight(name: name, kind: kind,
                                        coordinate: tile.coordinate(tileX: point.x, tileY: point.y, extent: extent)))
                }
            }
        }
        return sights
    }

    nonisolated private static func streetKind(_ properties: [String: String]) -> String? {
        guard let roadClass = properties["class"] else { return nil }
        if streetClasses.contains(roadClass) { return roadClass }
        if roadClass == "path", let subclass = properties["subclass"], pathSubclasses.contains(subclass) {
            return subclass
        }
        return nil
    }

    /// A stable id from the tile and the feature's position in it.
    nonisolated private static func streetID(tile: TileKey, feature: Int, piece: Int) -> Int64 {
        (Int64(tile.x) << 38) | (Int64(tile.y) << 22) | (Int64(feature & 0x3FFF) << 8) | Int64(piece)
    }

    /// Clips a line to the square 0...extent, splitting it where it leaves.
    nonisolated static func clip(_ line: [(x: Double, y: Double)], to extent: Double) -> [[(x: Double, y: Double)]] {
        var result: [[(x: Double, y: Double)]] = []
        var current: [(x: Double, y: Double)] = []
        for (a, b) in zip(line, line.dropFirst()) {
            guard let (start, end) = clipSegment(a, b, extent) else {
                if current.count >= 2 { result.append(current) }
                current = []
                continue
            }
            if let last = current.last, last.x == start.x, last.y == start.y {
                current.append(end)
            } else {
                if current.count >= 2 { result.append(current) }
                current = [start, end]
            }
        }
        if current.count >= 2 { result.append(current) }
        return result
    }

    /// Liang–Barsky clipping of one segment to the square 0...extent.
    nonisolated private static func clipSegment(
        _ a: (x: Double, y: Double), _ b: (x: Double, y: Double), _ extent: Double
    ) -> ((x: Double, y: Double), (x: Double, y: Double))? {
        let dx = b.x - a.x, dy = b.y - a.y
        var t0 = 0.0, t1 = 1.0
        for (p, q) in [(-dx, a.x), (dx, extent - a.x), (-dy, a.y), (dy, extent - a.y)] {
            if p == 0 {
                if q < 0 { return nil }
            } else {
                let r = q / p
                if p < 0 { t0 = max(t0, r) } else { t1 = min(t1, r) }
                if t0 > t1 { return nil }
            }
        }
        if t0 == 0, t1 == 1 { return (a, b) }
        return ((a.x + t0 * dx, a.y + t0 * dy), (a.x + t1 * dx, a.y + t1 * dy))
    }
}
