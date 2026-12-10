import Foundation
import Testing
@testable import Walkaround

@Suite("Reading map tiles (FR-9)")
struct VectorTileTests {
    let tile = TileKey(z: 14, x: 8935, y: 5784)

    func road(_ name: String?, _ roadClass: String, subclass: String? = nil,
              _ points: [(Int, Int)]) -> MVT.Feature {
        var properties = ["class": roadClass]
        if let name { properties["name"] = name }
        if let subclass { properties["subclass"] = subclass }
        return MVT.Feature(properties: properties, type: 2, geometry: MVT.lineGeometry(points))
    }

    func point(_ name: String, _ kind: String, _ at: (Int, Int)) -> MVT.Feature {
        MVT.Feature(properties: ["name": name, "class": kind], type: 1, geometry: MVT.pointGeometry(at))
    }

    func streets(_ features: [MVT.Feature]) throws -> [Street] {
        try StreetTileClient.streets(fromTileData: MVT.tile([MVT.layer("transportation_name", features: features)]),
                                     tile: tile)
    }

    @Test("FR-9.3: named streets of the walkable classes are read")
    func streetClasses() throws {
        let result = try streets([
            road("Ilica", "primary", [(100, 100), (500, 100)]),
            road("Vlaška", "minor", [(100, 200), (500, 200)]),
            road("Tkalčićeva", "path", subclass: "pedestrian", [(100, 300), (500, 300)]),
            road("Autocesta", "motorway", [(100, 400), (500, 400)]),
            road("Staza", "path", subclass: "footway", [(100, 500), (500, 500)]),
            road("Servisna", "service", [(100, 600), (500, 600)]),
            road(nil, "minor", [(100, 700), (500, 700)]),
            road("", "minor", [(100, 800), (500, 800)]),
        ])
        #expect(result.map(\.name) == ["Ilica", "Vlaška", "Tkalčićeva"])
        #expect(result.map(\.kind) == ["primary", "minor", "pedestrian"])
    }

    @Test("FR-9.9: street ids are unique and give back the tile")
    func ids() throws {
        let result = try streets([
            road("A", "minor", [(100, 100), (500, 100)]),
            road("B", "minor", [(100, 200), (500, 200)]),
        ])
        #expect(Set(result.map(\.id)).count == 2)
        #expect(result.allSatisfy { $0.tile == tile })
    }

    @Test("Street points land inside the tile, in the right place")
    func coordinates() throws {
        let result = try streets([road("A", "minor", [(0, 0), (4096, 4096)])])
        let points = try #require(result.first?.points)
        let bounds = tile.bounds
        #expect(abs(points[0].lat - bounds.north) < 1e-9)
        #expect(abs(points[0].lon - bounds.west) < 1e-9)
        #expect(abs(points[1].lat - bounds.south) < 1e-9)
        #expect(abs(points[1].lon - bounds.east) < 1e-9)
    }

    @Test("FR-9.4: lines are cut at the tile's edge")
    func clipped() throws {
        let result = try streets([road("A", "minor", [(-1000, 100), (5000, 100)])])
        #expect(result.count == 1)
        let bounds = tile.bounds
        for p in result[0].points {
            #expect(p.lon >= bounds.west - 1e-9 && p.lon <= bounds.east + 1e-9)
        }
    }

    @Test("FR-9.4: a line leaving and coming back is two pieces with different ids")
    func leavesAndReturns() throws {
        let result = try streets([road("A", "minor", [(100, 100), (100, -500), (300, -500), (300, 100)])])
        #expect(result.count == 2)
        #expect(Set(result.map(\.id)).count == 2)
    }

    @Test("FR-9.4: a line wholly outside the tile is dropped")
    func outside() throws {
        #expect(try streets([road("A", "minor", [(-500, -500), (-100, -100)])]).isEmpty)
    }

    @Test("FR-9.4: clipping single segments")
    func clipSegments() {
        let inside = StreetTileClient.clip([(1, 1), (5, 5)], to: 10)
        #expect(inside.count == 1)
        #expect(inside[0].map(\.x) == [1, 5])
        let crossing = StreetTileClient.clip([(-5, 5), (15, 5)], to: 10)
        #expect(crossing.count == 1)
        #expect(crossing[0].map(\.x) == [0, 10])
        #expect(StreetTileClient.clip([(-5, -5), (-1, -1)], to: 10).isEmpty)
        #expect(StreetTileClient.clip([(1, 1)], to: 10).isEmpty)
        #expect(StreetTileClient.clip([], to: 10).isEmpty)
        // A line along the edge stays.
        #expect(StreetTileClient.clip([(0, 0), (10, 0)], to: 10).count == 1)
    }

    @Test("FR-7.1, FR-9.4: places inside the tile are read, others and other kinds are not")
    func places() throws {
        let data = MVT.tile([MVT.layer("place", features: [
            point("Varaždin", "city", (2000, 2000)),
            point("Banfica", "suburb", (100, 100)),
            point("Hrvatska", "country", (2000, 2000)),
            point("Susjed", "suburb", (-50, 100)),
            point("Rub", "suburb", (4096, 100)),
        ])])
        let places = try StreetTileClient.places(fromTileData: data, tile: tile)
        #expect(places.map(\.name) == ["Varaždin", "Banfica"])
    }

    @Test("FR-8.1: sights read from the tile")
    func sights() throws {
        let data = MVT.tile([MVT.layer("poi", features: [
            point("Stari grad", "castle", (1000, 1000)),
            point("Crkva sv. Nikole", "place_of_worship", (1100, 1000)),
            point("Katedrala", "place_of_worship", (1200, 1000)),
            point("Kafić", "cafe", (1300, 1000)),
        ])])
        let sights = try StreetTileClient.sights(fromTileData: data, tile: tile)
        #expect(sights.map(\.name) == ["Stari grad", "Katedrala"])
    }

    @Test("Other layers are skipped, an empty tile has nothing")
    func otherLayers() throws {
        let data = MVT.tile([
            MVT.layer("water", features: [road("Sava", "minor", [(0, 0), (100, 100)])]),
            MVT.layer("transportation_name", features: [road("Ilica", "minor", [(0, 0), (100, 100)])]),
        ])
        #expect(try StreetTileClient.streets(fromTileData: data, tile: tile).map(\.name) == ["Ilica"])
        #expect(try StreetTileClient.streets(fromTileData: Data(), tile: tile).isEmpty)
    }

    @Test("A different extent is respected")
    func extent() throws {
        let data = MVT.tile([MVT.layer("transportation_name",
                                       features: [road("A", "minor", [(0, 0), (512, 512)])], extent: 512)])
        let s = try #require(try StreetTileClient.streets(fromTileData: data, tile: tile).first)
        #expect(abs(s.points[1].lat - tile.bounds.south) < 1e-9)
    }

    // MARK: Damaged data

    @Test("FR-9.5: a cut-off tile is an error, not a crash")
    func truncated() throws {
        let data = MVT.tile([MVT.layer("transportation_name",
                                       features: [road("Ilica", "minor", [(0, 0), (100, 100)])])])
        for length in 1..<data.count {
            // Any prefix may decode to fewer streets or fail; it must never crash.
            _ = try? StreetTileClient.streets(fromTileData: data.prefix(length), tile: tile)
        }
        #expect(throws: (any Error).self) {
            try StreetTileClient.streets(fromTileData: data.prefix(data.count - 3), tile: tile)
        }
    }

    @Test("FR-9.5: a length larger than the data is an error, not a crash", arguments: [
        // Layer field with a length of 2^63 and more.
        [0x1A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01] as [UInt8],
        // Layer field with a length of 2^63 - 1, which overflows when added to the position.
        [0x1A, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x7F],
        // A varint that never ends.
        [0x1A, 0xFF, 0xFF],
        // An unknown wire type.
        [0x0F, 0x00],
        // A fixed64 field with too few bytes.
        [0x09, 0x01, 0x02],
    ])
    func hugeLength(bytes: [UInt8]) {
        #expect(throws: (any Error).self) {
            try StreetTileClient.streets(fromTileData: Data(bytes), tile: tile)
        }
    }

    @Test("FR-9.5: a layer with an extent of zero or out of range is an error", arguments: [
        0 as UInt64, UInt64.max,
    ])
    func badExtent(extent: UInt64) {
        let layer = MVT.layer("transportation_name",
                              features: [road("A", "minor", [(0, 0), (10, 10)])], extent: extent)
        #expect(throws: (any Error).self) {
            try StreetTileClient.streets(fromTileData: MVT.tile([layer]), tile: tile)
        }
    }

    @Test("FR-9.5: random bytes never crash the decoder")
    func fuzz() {
        var generator = SystemRandomNumberGenerator()
        let valid = [UInt8](MVT.tile([MVT.layer("transportation_name",
                                                features: [road("Ilica", "minor", [(0, 0), (100, 100)])])]))
        for _ in 0..<2000 {
            var bytes = valid
            // Corrupt a few bytes of a valid tile, or use pure noise.
            if Bool.random(using: &generator) {
                for _ in 0..<Int.random(in: 1...4, using: &generator) {
                    bytes[Int.random(in: 0..<bytes.count, using: &generator)] = UInt8.random(in: 0...255, using: &generator)
                }
            } else {
                bytes = (0..<Int.random(in: 0...64, using: &generator)).map { _ in UInt8.random(in: 0...255, using: &generator) }
            }
            let data = Data(bytes)
            _ = try? StreetTileClient.streets(fromTileData: data, tile: tile)
            _ = try? StreetTileClient.places(fromTileData: data, tile: tile)
            _ = try? StreetTileClient.sights(fromTileData: data, tile: tile)
        }
    }
}
