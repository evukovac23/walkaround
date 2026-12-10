import Foundation
import Testing
@testable import Walkaround

@Suite("Geometry")
struct GeoTests {
    @Test("Distances match meters at street scale")
    func distance() {
        #expect(abs(Geo.distance(origin, at(100, 0)) - 100) < 0.01)
        #expect(abs(Geo.distance(origin, at(0, 100)) - 100) < 0.01)
        #expect(abs(Geo.distance(origin, at(30, 40)) - 50) < 0.01)
        #expect(Geo.distance(origin, origin) == 0)
        #expect(Geo.distance(at(10, 20), at(-5, 3)) == Geo.distance(at(-5, 3), at(10, 20)))
    }

    @Test("Distance to a segment clamps to its ends")
    func segmentDistance() {
        let a = origin, b = at(100, 0)
        #expect(abs(Geo.distance(from: at(50, 10), toSegment: a, b) - 10) < 0.01)
        #expect(abs(Geo.distance(from: at(-30, 40), toSegment: a, b) - 50) < 0.01)
        #expect(abs(Geo.distance(from: at(130, 40), toSegment: a, b) - 50) < 0.01)
        // A zero-length segment is a point.
        #expect(abs(Geo.distance(from: at(3, 4), toSegment: a, a) - 5) < 0.01)
    }

    @Test("Bounding boxes")
    func boundingBox() {
        let box = BoundingBox.around(origin, radius: 100)
        #expect(box.contains(origin))
        #expect(box.contains(at(99, -99)))
        #expect(!box.contains(at(101, 0)))
        #expect(abs(box.center.lat - origin.lat) < 1e-9)
        // Shrunk past its size the box contains nothing.
        let empty = box.inset(by: 150)
        #expect(!empty.contains(origin))
    }
}

@Suite("Map tiles")
struct TileKeyTests {
    @Test("FR-9.1: the tile containing a coordinate holds it")
    func containing() {
        let tile = TileKey(containing: origin, zoom: 14)
        #expect(tile.z == 14)
        #expect(tile.bounds.contains(origin))
        let center = tile.bounds.center
        #expect(TileKey(containing: center, zoom: 14) == tile)
    }

    @Test("Edge of the world: poles and the antimeridian stay in range", arguments: [
        Coordinate(lat: 90, lon: 180), Coordinate(lat: -90, lon: -180),
        Coordinate(lat: 89.99, lon: 179.9999), Coordinate(lat: 0, lon: 0),
        Coordinate(lat: -33.9, lon: -70.6),
    ])
    func inRange(_ c: Coordinate) {
        let tile = TileKey(containing: c, zoom: 14)
        #expect((0..<(1 << 14)).contains(tile.x))
        #expect((0..<(1 << 14)).contains(tile.y))
    }

    @Test("Eight neighbours, never the tile itself")
    func neighbours() {
        let tile = TileKey(z: 14, x: 10, y: 20)
        #expect(tile.neighbours.count == 8)
        #expect(Set(tile.neighbours).count == 8)
        #expect(!tile.neighbours.contains(tile))
        #expect(tile.neighbours.allSatisfy { abs($0.x - 10) <= 1 && abs($0.y - 20) <= 1 })
    }

    @Test("FR-9.9: a street id gives back its tile", arguments: [
        TileKey(z: 14, x: 0, y: 0), TileKey(z: 14, x: 8935, y: 5784),
        TileKey(z: 14, x: 16383, y: 16383),
    ])
    func streetTile(_ tile: TileKey) {
        for (feature, piece) in [(0, 0), (16383, 255), (1234, 7)] {
            let street = Street(id: streetID(tile: tile, feature: feature, piece: piece),
                                name: "X", kind: "minor", points: [])
            #expect(street.tile == tile)
        }
    }
}

@Suite("Walk grid (FR-4)")
struct WalkGridTests {
    @Test("FR-4.1: nearby points share a cell, points 10 m apart do not")
    func cells() {
        // The middle of a grid cell, so 1 m either way stays inside it.
        let base = Coordinate(lat: (926_000 + 0.5) * WalkGrid.latStep, lon: (233_300 + 0.5) * WalkGrid.lonStep)
        #expect(WalkGrid.cell(base) == WalkGrid.cell(at(1, 1, from: base)))
        #expect(WalkGrid.cell(base) != WalkGrid.cell(at(10, 0, from: base)))
        #expect(WalkGrid.cell(base) != WalkGrid.cell(at(0, 10, from: base)))
    }

    @Test("FR-4.3: neighbours work across the equator and the prime meridian", arguments: [
        Coordinate(lat: 0, lon: 0), Coordinate(lat: -33.9, lon: -70.6),
        Coordinate(lat: 40.7, lon: -74.0), Coordinate(lat: -33.9, lon: 151.2),
    ])
    func neighbours(_ c: Coordinate) {
        let cell = WalkGrid.cell(c)
        let around = WalkGrid.neighborhood(cell)
        #expect(around.count == 9)
        #expect(Set(around).count == 9)
        #expect(around.contains(cell))
        // Points one cell away in every direction are neighbours.
        for (east, north) in [(-5.0, 0.0), (5, 0), (0, -5), (0, 5), (5, 5), (-5, -5)] {
            #expect(around.contains(WalkGrid.cell(at(east, north, from: c))))
        }
        // Points far away are not.
        #expect(!around.contains(WalkGrid.cell(at(30, 0, from: c))))
        #expect(!around.contains(WalkGrid.cell(at(0, -30, from: c))))
    }

    @Test("FR-4.3: crossing zero latitude and longitude between neighbouring cells")
    func signBoundary() {
        let west = Coordinate(lat: 0.00001, lon: -0.00001)
        let east = Coordinate(lat: -0.00001, lon: 0.00001)
        #expect(WalkGrid.cell(west) != WalkGrid.cell(east))
        #expect(WalkGrid.neighborhood(WalkGrid.cell(west)).contains(WalkGrid.cell(east)))
    }

    @Test("FR-4.2: a piece is walked when its own cells are saved")
    func walkedRoundTrip() {
        let start = origin, end = at(20, 0)
        let cells = WalkGrid.cells(from: start, to: end)
        #expect(WalkGrid.isWalked(from: start, to: end, walkedCells: cells))
        // Walking the other way counts the same.
        #expect(WalkGrid.isWalked(from: end, to: start, walkedCells: cells))
    }

    @Test("FR-4.2: nothing saved, or saved 30 m away, is not walked")
    func notWalked() {
        let start = origin, end = at(20, 0)
        #expect(!WalkGrid.isWalked(from: start, to: end, walkedCells: []))
        let parallel = WalkGrid.cells(from: at(0, 30), to: at(20, 30))
        #expect(!WalkGrid.isWalked(from: start, to: end, walkedCells: parallel))
    }

    @Test("FR-4.2: under 75 % of the piece covered is not walked")
    func share() {
        let start = origin, end = at(100, 0)
        let half = WalkGrid.cells(from: start, to: at(50, 0))
        #expect(!WalkGrid.isWalked(from: start, to: end, walkedCells: half))
        let most = WalkGrid.cells(from: start, to: at(90, 0))
        #expect(WalkGrid.isWalked(from: start, to: end, walkedCells: most))
    }

    @Test("A zero-length piece still has samples")
    func zeroLength() {
        #expect(WalkGrid.samples(from: origin, to: origin).count == 2)
        #expect(WalkGrid.isWalked(from: origin, to: origin, walkedCells: [WalkGrid.cell(origin)]))
    }
}
