import Foundation
@testable import Walkaround

/// A place in Varaždin, used as the origin for street layouts in meters.
let origin = Coordinate(lat: 46.3057, lon: 16.3366)

/// The coordinate `east` and `north` meters from `base`.
func at(_ east: Double, _ north: Double, from base: Coordinate = origin) -> Coordinate {
    Coordinate(lat: base.lat + north / Geo.metersPerDegreeLat,
               lon: base.lon + east / Geo.metersPerDegreeLon(atLatitude: base.lat))
}

/// A street id that encodes `tile`, the way `StreetTileClient` builds them.
func streetID(tile: TileKey = TileKey(z: 14, x: 8935, y: 5784), feature: Int, piece: Int = 0) -> Int64 {
    (Int64(tile.x) << 38) | (Int64(tile.y) << 22) | (Int64(feature & 0x3FFF) << 8) | Int64(piece)
}

/// A straight street from `start` to `end`, in meters from `base`.
func street(_ feature: Int, _ name: String, from start: (Double, Double), to end: (Double, Double),
            base: Coordinate = origin, tile: TileKey = TileKey(z: 14, x: 8935, y: 5784)) -> Street {
    Street(id: streetID(tile: tile, feature: feature), name: name, kind: "minor",
           points: [at(start.0, start.1, from: base), at(end.0, end.1, from: base)])
}

/// A fresh, empty folder for one test's files.
func temporaryDirectory() -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("WalkaroundTests-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

let t0 = Date(timeIntervalSinceReferenceDate: 800_000_000)

/// Builds Mapbox Vector Tile bytes for decoder tests.
enum MVT {
    static func varint(_ value: UInt64) -> [UInt8] {
        var value = value
        var bytes: [UInt8] = []
        repeat {
            var byte = UInt8(value & 0x7F)
            value >>= 7
            if value != 0 { byte |= 0x80 }
            bytes.append(byte)
        } while value != 0
        return bytes
    }

    static func key(_ field: Int, _ wireType: Int) -> [UInt8] {
        varint(UInt64(field << 3 | wireType))
    }

    static func bytesField(_ field: Int, _ bytes: [UInt8]) -> [UInt8] {
        key(field, 2) + varint(UInt64(bytes.count)) + bytes
    }

    static func zigzag(_ n: Int) -> UInt64 {
        UInt64(bitPattern: Int64((n << 1) ^ (n >> 63)))
    }

    /// Geometry commands for one line string through `points` (tile units).
    static func lineGeometry(_ points: [(Int, Int)]) -> [UInt64] {
        var commands: [UInt64] = []
        var x = 0, y = 0
        for (i, point) in points.enumerated() {
            if i == 0 { commands.append(UInt64(1 | (1 << 3))) }
            if i == 1 { commands.append(UInt64(2 | ((points.count - 1) << 3))) }
            commands += [zigzag(point.0 - x), zigzag(point.1 - y)]
            x = point.0
            y = point.1
        }
        return commands
    }

    static func pointGeometry(_ point: (Int, Int)) -> [UInt64] {
        [UInt64(1 | (1 << 3)), zigzag(point.0), zigzag(point.1)]
    }

    struct Feature {
        var properties: [String: String]
        /// 1 = point, 2 = line string.
        var type: Int
        var geometry: [UInt64]
    }

    static func layer(_ name: String, features: [Feature], extent: UInt64 = 4096) -> [UInt8] {
        var keys: [String] = []
        var values: [String] = []
        var body = bytesField(1, Array(name.utf8))
        for feature in features {
            var tags: [UInt8] = []
            for (k, v) in feature.properties.sorted(by: { $0.key < $1.key }) {
                if !keys.contains(k) { keys.append(k) }
                if !values.contains(v) { values.append(v) }
                tags += varint(UInt64(keys.firstIndex(of: k)!)) + varint(UInt64(values.firstIndex(of: v)!))
            }
            var encoded = bytesField(2, tags)
            encoded += key(3, 0) + varint(UInt64(feature.type))
            encoded += bytesField(4, feature.geometry.flatMap(varint))
            body += bytesField(2, encoded)
        }
        for k in keys { body += bytesField(3, Array(k.utf8)) }
        for v in values { body += bytesField(4, bytesField(1, Array(v.utf8))) }
        body += key(5, 0) + varint(extent)
        body += key(15, 0) + varint(2)
        return body
    }

    static func tile(_ layers: [[UInt8]]) -> Data {
        Data(layers.flatMap { bytesField(3, $0) })
    }
}
