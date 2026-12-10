import Foundation

/// A z/x/y map tile in the Web Mercator tiling scheme.
struct TileKey: Hashable, Codable, CustomStringConvertible {
    let z: Int
    let x: Int
    let y: Int

    /// The tile containing `c` at zoom `z`.
    init(containing c: Coordinate, zoom z: Int) {
        let n = Double(1 << z)
        let latRad = c.lat * .pi / 180
        self.z = z
        x = min(Int(n) - 1, max(0, Int(((c.lon + 180) / 360 * n).rounded(.down))))
        y = min(Int(n) - 1, max(0, Int(((1 - asinh(tan(latRad)) / .pi) / 2 * n).rounded(.down))))
    }

    init(z: Int, x: Int, y: Int) {
        self.z = z
        self.x = x
        self.y = y
    }

    var description: String { "\(z)/\(x)/\(y)" }

    /// Converts a position inside the tile, in tile units from 0 to
    /// `extent`, to a coordinate.
    func coordinate(tileX px: Double, tileY py: Double, extent: Double) -> Coordinate {
        let n = Double(1 << z)
        let worldX = (Double(x) + px / extent) / n
        let worldY = (Double(y) + py / extent) / n
        let lon = worldX * 360 - 180
        let lat = atan(sinh(.pi * (1 - 2 * worldY))) * 180 / .pi
        return Coordinate(lat: lat, lon: lon)
    }

    var bounds: BoundingBox {
        let northWest = coordinate(tileX: 0, tileY: 0, extent: 1)
        let southEast = coordinate(tileX: 1, tileY: 1, extent: 1)
        return BoundingBox(south: southEast.lat, west: northWest.lon, north: northWest.lat, east: southEast.lon)
    }
}

/// A minimal decoder for Mapbox Vector Tiles (MVT 2.x), the format the
/// OpenFreeMap tiles use. Only point and line features are decoded; that
/// is all the app needs.
enum VectorTile {
    struct Layer {
        let name: String
        let extent: Int
        let features: [Feature]
    }

    struct Feature {
        let properties: [String: String]
        /// Line strings in tile units (0...extent, may reach a bit beyond).
        let lines: [[(x: Double, y: Double)]]
        /// Points in tile units, for point features such as place names.
        var points: [(x: Double, y: Double)] = []
    }

    enum DecodingError: Error {
        case truncated
        case malformed
    }

    /// Decodes the layers named in `layerNames`, skipping all others.
    static func decode(_ data: Data, layers layerNames: Set<String>) throws -> [Layer] {
        var reader = ProtobufReader(data: data)
        var layers: [Layer] = []
        while let (field, wireType) = try reader.nextField() {
            if field == 3, wireType == 2 {
                var layerReader = ProtobufReader(data: try reader.lengthDelimited())
                if let layer = try decodeLayer(&layerReader, onlyIf: layerNames) {
                    layers.append(layer)
                }
            } else {
                try reader.skip(wireType: wireType)
            }
        }
        return layers
    }

    private enum RawValue {
        case string(String)
        case number(String)
    }

    private struct RawFeature {
        var tags: [UInt32] = []
        var type: UInt64 = 0
        var geometry: [UInt32] = []
    }

    private static func decodeLayer(_ reader: inout ProtobufReader, onlyIf names: Set<String>) throws -> Layer? {
        var name = ""
        var extent = 4096
        var keys: [String] = []
        var values: [RawValue] = []
        var rawFeatures: [Data] = []

        while let (field, wireType) = try reader.nextField() {
            switch (field, wireType) {
            case (1, 2):
                name = String(decoding: try reader.lengthDelimited(), as: UTF8.self)
                // Layer names come first in practice; stop early for unwanted layers.
                if !names.contains(name) { return nil }
            case (2, 2):
                rawFeatures.append(try reader.lengthDelimited())
            case (3, 2):
                keys.append(String(decoding: try reader.lengthDelimited(), as: UTF8.self))
            case (4, 2):
                var valueReader = ProtobufReader(data: try reader.lengthDelimited())
                values.append(try decodeValue(&valueReader))
            case (5, 0):
                // A zero or absurd extent would turn every point into NaN or infinity.
                guard let value = Int(exactly: try reader.varint()), (1...1 << 24).contains(value) else {
                    throw DecodingError.malformed
                }
                extent = value
            default:
                try reader.skip(wireType: wireType)
            }
        }
        guard names.contains(name) else { return nil }

        var features: [Feature] = []
        for raw in rawFeatures {
            var featureReader = ProtobufReader(data: raw)
            let feature = try decodeRawFeature(&featureReader)
            // 1 = POINT, 2 = LINESTRING
            guard feature.type == 1 || feature.type == 2 else { continue }
            var properties: [String: String] = [:]
            var i = 0
            while i + 1 < feature.tags.count {
                let key = Int(feature.tags[i]), value = Int(feature.tags[i + 1])
                if keys.indices.contains(key), values.indices.contains(value) {
                    switch values[value] {
                    case .string(let s), .number(let s): properties[keys[key]] = s
                    }
                }
                i += 2
            }
            if feature.type == 1 {
                features.append(Feature(properties: properties, lines: [],
                                        points: decodePoints(feature.geometry)))
            } else {
                features.append(Feature(properties: properties, lines: decodeLines(feature.geometry)))
            }
        }
        return Layer(name: name, extent: extent, features: features)
    }

    private static func decodeRawFeature(_ reader: inout ProtobufReader) throws -> RawFeature {
        var feature = RawFeature()
        while let (field, wireType) = try reader.nextField() {
            switch (field, wireType) {
            case (2, 2): feature.tags = try reader.packedVarints().map { UInt32(truncatingIfNeeded: $0) }
            case (3, 0): feature.type = try reader.varint()
            case (4, 2): feature.geometry = try reader.packedVarints().map { UInt32(truncatingIfNeeded: $0) }
            default: try reader.skip(wireType: wireType)
            }
        }
        return feature
    }

    private static func decodeValue(_ reader: inout ProtobufReader) throws -> RawValue {
        var result = RawValue.string("")
        while let (field, wireType) = try reader.nextField() {
            switch (field, wireType) {
            case (1, 2): result = .string(String(decoding: try reader.lengthDelimited(), as: UTF8.self))
            case (2, 5): result = .number(String(Float(bitPattern: try reader.fixed32())))
            case (3, 1): result = .number(String(Double(bitPattern: try reader.fixed64())))
            case (4, 0): result = .number(String(Int64(bitPattern: try reader.varint())))
            case (5, 0): result = .number(String(try reader.varint()))
            case (6, 0): result = .number(String(zigzag(try reader.varint())))
            case (7, 0): result = .number(try reader.varint() != 0 ? "true" : "false")
            default: try reader.skip(wireType: wireType)
            }
        }
        return result
    }

    /// Runs the MVT geometry commands: MoveTo (1) starts a line, LineTo (2)
    /// extends it. Coordinates are zigzag-encoded deltas.
    private static func decodeLines(_ commands: [UInt32]) -> [[(x: Double, y: Double)]] {
        var lines: [[(x: Double, y: Double)]] = []
        var current: [(x: Double, y: Double)] = []
        var x: Int64 = 0, y: Int64 = 0
        var i = 0
        while i < commands.count {
            let command = commands[i] & 0x7
            let count = Int(commands[i] >> 3)
            i += 1
            switch command {
            case 1, 2:
                for _ in 0..<count {
                    guard i + 1 < commands.count else { return lines }
                    x += zigzag(UInt64(commands[i]))
                    y += zigzag(UInt64(commands[i + 1]))
                    i += 2
                    if command == 1 {
                        if current.count >= 2 { lines.append(current) }
                        current = []
                    }
                    current.append((Double(x), Double(y)))
                }
            default:
                // ClosePath (7) has no parameters and only appears in polygons.
                break
            }
        }
        if current.count >= 2 { lines.append(current) }
        return lines
    }

    /// Runs the MoveTo commands of a point feature.
    private static func decodePoints(_ commands: [UInt32]) -> [(x: Double, y: Double)] {
        var points: [(x: Double, y: Double)] = []
        var x: Int64 = 0, y: Int64 = 0
        var i = 0
        while i < commands.count {
            let command = commands[i] & 0x7
            let count = Int(commands[i] >> 3)
            i += 1
            guard command == 1 else { break }
            for _ in 0..<count {
                guard i + 1 < commands.count else { return points }
                x += zigzag(UInt64(commands[i]))
                y += zigzag(UInt64(commands[i + 1]))
                i += 2
                points.append((Double(x), Double(y)))
            }
        }
        return points
    }

    private static func zigzag(_ n: UInt64) -> Int64 {
        Int64(bitPattern: n >> 1) ^ -Int64(bitPattern: n & 1)
    }
}

/// Reads the protobuf wire format.
private struct ProtobufReader {
    private let bytes: [UInt8]
    private var position = 0

    init(data: Data) {
        bytes = [UInt8](data)
    }

    mutating func nextField() throws -> (field: Int, wireType: Int)? {
        guard position < bytes.count else { return nil }
        let key = try varint()
        return (Int(key >> 3), Int(key & 0x7))
    }

    mutating func varint() throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while true {
            guard position < bytes.count, shift < 64 else { throw VectorTile.DecodingError.truncated }
            let byte = bytes[position]
            position += 1
            result |= UInt64(byte & 0x7F) << shift
            if byte & 0x80 == 0 { return result }
            shift += 7
        }
    }

    mutating func fixed32() throws -> UInt32 {
        guard position + 4 <= bytes.count else { throw VectorTile.DecodingError.truncated }
        var value: UInt32 = 0
        for i in 0..<4 { value |= UInt32(bytes[position + i]) << (8 * UInt32(i)) }
        position += 4
        return value
    }

    mutating func fixed64() throws -> UInt64 {
        guard position + 8 <= bytes.count else { throw VectorTile.DecodingError.truncated }
        var value: UInt64 = 0
        for i in 0..<8 { value |= UInt64(bytes[position + i]) << (8 * UInt64(i)) }
        position += 8
        return value
    }

    mutating func lengthDelimited() throws -> Data {
        // A damaged tile may claim more bytes than Int holds or than are left.
        guard let length = Int(exactly: try varint()), length <= bytes.count - position else {
            throw VectorTile.DecodingError.truncated
        }
        defer { position += length }
        return Data(bytes[position..<position + length])
    }

    mutating func packedVarints() throws -> [UInt64] {
        var inner = ProtobufReader(data: try lengthDelimited())
        var values: [UInt64] = []
        while inner.position < inner.bytes.count {
            values.append(try inner.varint())
        }
        return values
    }

    mutating func skip(wireType: Int) throws {
        switch wireType {
        case 0: _ = try varint()
        case 1: _ = try fixed64()
        case 2: _ = try lengthDelimited()
        case 5: _ = try fixed32()
        default: throw VectorTile.DecodingError.malformed
        }
        guard position <= bytes.count else { throw VectorTile.DecodingError.truncated }
    }
}
