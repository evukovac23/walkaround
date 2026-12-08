import Foundation

/// Downloaded streets and places and the map tiles they came from, saved as a JSON
/// file in the app's private Application Support folder.
final class StreetStore {
    private struct Snapshot: Codable {
        var tiles: [TileKey]
        var streets: [Street]
        /// Missing in files saved before places were read.
        var places: [TileKey: [Place]]?
        /// Missing in files saved before sights were read.
        var sights: [TileKey: [Sight]]?
    }

    private(set) var streets: [Int64: Street] = [:]
    private(set) var tiles: Set<TileKey> = []
    private(set) var placesByTile: [TileKey: [Place]] = [:]
    private(set) var sightsByTile: [TileKey: [Sight]] = [:]

    var places: [Place] { placesByTile.values.flatMap { $0 } }
    var sights: [Sight] {
        sightsByTile.values.flatMap { $0 }.filter { Sight.isSight(kind: $0.kind, name: $0.name) }
    }

    /// Tiles saved before places or sights were read, to download again.
    var tilesWithoutPlaces: [TileKey] {
        tiles.filter { placesByTile[$0] == nil || sightsByTile[$0] == nil }
            .sorted { ($0.x, $0.y) < ($1.x, $1.y) }
    }

    private let fileURL: URL

    init(directory: URL = StreetStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("street-tiles.json")
        // Streets from version 0.1 came from Overpass; they are replaced by tiles.
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("streets.json"))
        load()
    }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Walkaround", isDirectory: true)
    }

    /// Tiles needed to cover everything within `margin` meters of
    /// `coordinate` that are not on the device yet.
    func missingTiles(around coordinate: Coordinate, margin: Double) -> [TileKey] {
        let box = BoundingBox.around(coordinate, radius: margin)
        let corners = [
            coordinate,
            Coordinate(lat: box.north, lon: box.west), Coordinate(lat: box.north, lon: box.east),
            Coordinate(lat: box.south, lon: box.west), Coordinate(lat: box.south, lon: box.east),
        ]
        var needed: [TileKey] = []
        for corner in corners {
            let tile = TileKey(containing: corner, zoom: StreetTileClient.zoom)
            if !tiles.contains(tile), !needed.contains(tile) {
                needed.append(tile)
            }
        }
        return needed
    }

    /// Adds the streets and places of a downloaded tile and saves to disk.
    /// A tile downloaded again replaces what it had before.
    func add(_ contents: TileContents, fromTile tile: TileKey) throws {
        if tiles.contains(tile) {
            streets = streets.filter { $0.value.tile != tile }
        }
        for street in contents.streets {
            streets[street.id] = street
        }
        tiles.insert(tile)
        placesByTile[tile] = contents.places
        sightsByTile[tile] = contents.sights
        try save()
    }

    func deleteAll() throws {
        streets = [:]
        tiles = []
        placesByTile = [:]
        sightsByTile = [:]
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        tiles = Set(snapshot.tiles)
        placesByTile = snapshot.places ?? [:]
        sightsByTile = snapshot.sights ?? [:]
        streets = Dictionary(snapshot.streets.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    }

    private func save() throws {
        let snapshot = Snapshot(tiles: Array(tiles), streets: Array(streets.values),
                                places: placesByTile, sights: sightsByTile)
        let data = try JSONEncoder().encode(snapshot)
        try LocalFile.write(data, to: fileURL)
    }
}

/// Writes app data atomically with file protection. Files stay readable
/// after the first unlock so a walk can be saved while the phone is locked.
enum LocalFile {
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
