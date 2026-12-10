import Foundation
import Testing
@testable import Walkaround

@Suite("Saved progress (FR-4, FR-10)")
struct ProgressStoreTests {
    let directory = temporaryDirectory()
    var file: URL { directory.appendingPathComponent("progress.json") }

    @Test("A new store is empty and has no file")
    func empty() {
        let store = ProgressStore(directory: directory)
        #expect(store.walkedCells.isEmpty)
        #expect(store.completedStreets.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test("FR-4.1: cells are saved and read back")
    func persists() throws {
        let store = ProgressStore(directory: directory)
        #expect(try store.add([1, 2, 3]))
        #expect(try !store.add([2, 3]))
        #expect(try store.add([3, 4]))
        try store.markCompleted(["Ilica"], at: t0)
        try store.markVisited("Muzej@1,2", at: t0)
        _ = try store.markNeighbourhoodsCompleted(["Centar@1,2"], at: t0)

        let reloaded = ProgressStore(directory: directory)
        #expect(reloaded.walkedCells == [1, 2, 3, 4])
        #expect(reloaded.completedStreets == ["Ilica": t0])
        #expect(reloaded.visitedSights == ["Muzej@1,2": t0])
        #expect(reloaded.completedNeighbourhoods == ["Centar@1,2": t0])
    }

    @Test("FR-4.1: negative cell numbers (south and west) survive saving")
    func negativeCells() throws {
        let cells = Set([Coordinate(lat: -33.45, lon: -70.66), Coordinate(lat: 0, lon: -0.0001)].map(WalkGrid.cell))
        try ProgressStore(directory: directory).add(cells)
        #expect(ProgressStore(directory: directory).walkedCells == cells)
    }

    @Test("FR-4.8: the first completion date is kept")
    func firstCompletionWins() throws {
        let store = ProgressStore(directory: directory)
        try store.markCompleted(["Ilica"], at: t0)
        try store.markCompleted(["Ilica", "Vlaška"], at: t0 + 500)
        #expect(store.completedStreets == ["Ilica": t0, "Vlaška": t0 + 500])
    }

    @Test("FR-8.2: a sight's first visit is kept")
    func firstVisitWins() throws {
        let store = ProgressStore(directory: directory)
        #expect(try store.markVisited("s", at: t0))
        #expect(try !store.markVisited("s", at: t0 + 10))
        #expect(store.visitedSights["s"] == t0)
    }

    @Test("FR-7.6: only newly completed neighbourhoods are returned, so each medal shows once")
    func newNeighbourhoodsOnly() throws {
        let store = ProgressStore(directory: directory)
        #expect(try store.markNeighbourhoodsCompleted(["a", "b"], at: t0).sorted() == ["a", "b"])
        #expect(try store.markNeighbourhoodsCompleted(["a", "b", "city:X"], at: t0 + 1) == ["city:X"])
        #expect(try store.markNeighbourhoodsCompleted(["a"], at: t0 + 2).isEmpty)
    }

    @Test("FR-5.5: resetting a street removes its cells and its completion date")
    func removeStreet() throws {
        let store = ProgressStore(directory: directory)
        try store.add([1, 2, 3])
        try store.markCompleted(["Ilica", "Vlaška"], at: t0)
        try store.remove([2, 3, 99], completedStreet: "Ilica")
        let reloaded = ProgressStore(directory: directory)
        #expect(reloaded.walkedCells == [1])
        #expect(reloaded.completedStreets == ["Vlaška": t0])
    }

    @Test("FR-4.4: the file holds only cells and dates, never a route")
    func noRouteSaved() throws {
        let store = ProgressStore(directory: directory)
        try store.add([1, 2])
        try store.markCompleted(["Ilica"], at: t0)
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let allowed: Set<String> = ["walkedCells", "completedStreets", "completedNeighbourhoods", "visitedSights"]
        #expect(Set(json.keys).isSubset(of: allowed))
        let exported = try #require(try JSONSerialization.jsonObject(with: store.exportData()) as? [String: Any])
        #expect(Set(exported.keys).isSubset(of: allowed))
    }

    @Test("FR-4.6: a damaged file loads as empty progress and is replaced on the next save",
          arguments: ["", "{", "null", "[]", "{\"walkedCells\": \"oops\"}", "\u{0}\u{1}\u{2}"])
    func damagedFile(contents: String) throws {
        try Data(contents.utf8).write(to: file)
        let store = ProgressStore(directory: directory)
        #expect(store.walkedCells.isEmpty)
        try store.add([7])
        #expect(ProgressStore(directory: directory).walkedCells == [7])
    }

    @Test("FR-4.7: progress from version 0.1 is read and cleared once converted")
    func legacy() throws {
        try Data(#"{"walkedChunks": ["123:0", "123:1"]}"#.utf8).write(to: file)
        let store = ProgressStore(directory: directory)
        #expect(store.legacyChunkIDs == ["123:0", "123:1"])
        try store.finishMigration(with: [5, 6])
        let reloaded = ProgressStore(directory: directory)
        #expect(reloaded.legacyChunkIDs.isEmpty)
        #expect(reloaded.walkedCells == [5, 6])
    }

    @Test("FR-10.2, FR-10.3: export and import into another phone")
    func exportImport() throws {
        let phone = ProgressStore(directory: directory)
        try phone.add([1, 2, 3])
        try phone.markCompleted(["Ilica"], at: t0)
        try phone.markVisited("Muzej", at: t0)
        _ = try phone.markNeighbourhoodsCompleted(["Centar"], at: t0)
        let backup = try phone.exportData()

        let other = ProgressStore(directory: temporaryDirectory())
        try other.add([3, 4])
        try other.markCompleted(["Ilica"], at: t0 - 1000)   // completed earlier here
        try other.markCompleted(["Vlaška"], at: t0 + 1000)
        try other.merge(exported: backup)

        #expect(other.walkedCells == [1, 2, 3, 4])
        #expect(other.completedStreets == ["Ilica": t0 - 1000, "Vlaška": t0 + 1000])
        #expect(other.visitedSights == ["Muzej": t0])
        #expect(other.completedNeighbourhoods == ["Centar": t0])
    }

    @Test("FR-10.3: importing the same file twice changes nothing")
    func importTwice() throws {
        let store = ProgressStore(directory: directory)
        try store.add([1, 2])
        try store.markCompleted(["Ilica"], at: t0)
        let backup = try store.exportData()
        try store.merge(exported: backup)
        try store.merge(exported: backup)
        #expect(store.walkedCells == [1, 2])
        #expect(store.completedStreets == ["Ilica": t0])
    }

    @Test("FR-10.3: an older backup with only cells imports")
    func minimalBackup() throws {
        let store = ProgressStore(directory: directory)
        try store.merge(exported: Data(#"{"walkedCells": [10, 11]}"#.utf8))
        #expect(store.walkedCells == [10, 11])
        let empty = ProgressStore(directory: temporaryDirectory())
        try empty.merge(exported: Data(#"{"walkedCells": []}"#.utf8))
        #expect(empty.walkedCells.isEmpty)
    }

    @Test("FR-10.4: a file that is not a backup is refused and nothing changes", arguments: [
        "", "hello", "{}", "[]", #"{"walkedChunks": ["1:2"]}"#,
        #"{"walkedCells": [1], "completedStreets": {"Ilica": "yesterday"}}"#,
        #"{"walkedCells": [1.5]}"#,
    ])
    func refused(contents: String) throws {
        let store = ProgressStore(directory: directory)
        try store.add([1])
        #expect(throws: ProgressStore.ImportError.self) {
            try store.merge(exported: Data(contents.utf8))
        }
        #expect(store.walkedCells == [1])
        #expect(ProgressStore(directory: directory).walkedCells == [1])
    }

    @Test("FR-10.5: deleting progress removes the file")
    func deleteAll() throws {
        let store = ProgressStore(directory: directory)
        try store.add([1])
        try store.markVisited("s", at: t0)
        try store.deleteAll()
        #expect(store.walkedCells.isEmpty)
        #expect(store.visitedSights.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(ProgressStore(directory: directory).walkedCells.isEmpty)
        // Deleting again, with no file, is fine.
        try store.deleteAll()
    }
}

@Suite("Downloaded streets (FR-9)")
struct StreetStoreTests {
    let directory = temporaryDirectory()
    let tile = TileKey(z: 14, x: 8935, y: 5784)

    func contents(_ streets: [Street], sights: [Sight] = [], places: [Place] = []) -> TileContents {
        TileContents(streets: streets, places: places, sights: sights)
    }

    @Test("FR-9.2: near the middle of a tile one tile covers 300 m around")
    func middleOfTile() throws {
        let store = StreetStore(directory: directory)
        let middle = tile.bounds.center
        #expect(store.missingTiles(around: middle, margin: 300) == [tile])
        try store.add(contents([]), fromTile: tile)
        #expect(store.missingTiles(around: middle, margin: 300).isEmpty)
    }

    @Test("FR-9.2: at a tile corner the four tiles meeting there are needed, each once")
    func corner() {
        let store = StreetStore(directory: directory)
        let corner = tile.coordinate(tileX: 0, tileY: 0, extent: 1)
        let needed = store.missingTiles(around: corner, margin: 300)
        #expect(needed.count == 4)
        #expect(Set(needed).count == 4)
        #expect(needed.contains(tile))
    }

    @Test("Streets, places and sights are saved and read back")
    func persists() throws {
        let s = street(1, "Ilica", from: (0, 0), to: (100, 0), tile: tile)
        let sight = Sight(name: "Gradski muzej", kind: "museum", coordinate: origin)
        let place = Place(name: "Centar", kind: "suburb", coordinate: origin)
        try StreetStore(directory: directory).add(contents([s], sights: [sight], places: [place]), fromTile: tile)
        let reloaded = StreetStore(directory: directory)
        #expect(reloaded.streets[s.id] == s)
        #expect(reloaded.tiles == [tile])
        #expect(reloaded.sights == [sight])
        #expect(reloaded.places == [place])
        #expect(reloaded.tilesWithoutPlaces.isEmpty)
    }

    @Test("FR-9.6: a tile downloaded again replaces its streets and keeps other tiles'")
    func redownload() throws {
        let other = TileKey(z: 14, x: tile.x + 1, y: tile.y)
        let old = street(1, "Old", from: (0, 0), to: (10, 0), tile: tile)
        let kept = street(2, "Kept", from: (0, 0), to: (10, 0), tile: tile)
        let neighbour = street(1, "Neighbour", from: (0, 0), to: (10, 0), tile: other)
        let store = StreetStore(directory: directory)
        try store.add(contents([old, kept]), fromTile: tile)
        try store.add(contents([neighbour]), fromTile: other)
        try store.add(contents([kept]), fromTile: tile)
        #expect(Set(store.streets.values.map(\.name)) == ["Kept", "Neighbour"])
        #expect(Set(StreetStore(directory: directory).streets.values.map(\.name)) == ["Kept", "Neighbour"])
    }

    @Test("FR-8.1: sights that are not sights are filtered out when read")
    func sightFilter() throws {
        let store = StreetStore(directory: directory)
        let chapel = Sight(name: "Kapelica", kind: "place_of_worship", coordinate: origin)
        let museum = Sight(name: "Muzej", kind: "museum", coordinate: origin)
        try store.add(contents([], sights: [chapel, museum]), fromTile: tile)
        #expect(store.sights == [museum])
    }

    @Test("Files from before places and sights were read ask for those tiles again")
    func oldFile() throws {
        let s = street(1, "Ilica", from: (0, 0), to: (100, 0), tile: tile)
        let old = try JSONSerialization.data(withJSONObject: [
            "tiles": [["z": 14, "x": tile.x, "y": tile.y]],
            "streets": [try JSONSerialization.jsonObject(with: JSONEncoder().encode(s))],
        ])
        try old.write(to: directory.appendingPathComponent("street-tiles.json"))
        let store = StreetStore(directory: directory)
        #expect(store.streets.count == 1)
        #expect(store.tilesWithoutPlaces == [tile])
    }

    @Test("A damaged file loads as no streets", arguments: ["", "{", #"{"tiles": 3}"#])
    func damaged(contents: String) throws {
        try Data(contents.utf8).write(to: directory.appendingPathComponent("street-tiles.json"))
        let store = StreetStore(directory: directory)
        #expect(store.streets.isEmpty)
        #expect(store.tiles.isEmpty)
    }

    @Test("Streets from version 0.1 are deleted")
    func legacyFileRemoved() throws {
        let legacy = directory.appendingPathComponent("streets.json")
        try Data("[]".utf8).write(to: legacy)
        _ = StreetStore(directory: directory)
        #expect(!FileManager.default.fileExists(atPath: legacy.path))
    }

    @Test("FR-10.5: deleting all data removes the streets and the file")
    func deleteAll() throws {
        let store = StreetStore(directory: directory)
        try store.add(contents([street(1, "A", from: (0, 0), to: (10, 0), tile: tile)]), fromTile: tile)
        try store.deleteAll()
        #expect(store.streets.isEmpty)
        #expect(store.tiles.isEmpty)
        #expect(StreetStore(directory: directory).tiles.isEmpty)
    }
}
