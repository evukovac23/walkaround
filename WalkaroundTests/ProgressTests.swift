import Foundation
import Testing
@testable import Walkaround

@Suite("Statistics (FR-5)")
struct ProgressSummaryTests {
    /// Streets far enough apart that walking one never touches another.
    /// Lengths stay just under multiples of 20 m, so each piece is just
    /// under 20 m and the piece counts are exact: 199 m is 10 pieces, 99 m is 5.
    let streets: [Street] = [
        street(1, "Ilica", from: (0, 0), to: (199, 0)),
        street(2, "Ilica", from: (0, 500), to: (99, 500)),        // another way of the same street
        street(3, "Bakačeva", from: (0, 1000), to: (99, 1000)),
        street(4, "Augusta Šenoe", from: (0, 1500), to: (99, 1500)),
        street(5, "Zagrebačka", from: (0, 2000), to: (99, 2000)),
    ]

    func summary(walking: [Int64: Int], completedAt: [String: Date] = [:]) -> ProgressSummary {
        let m = StreetMatcher(streets: streets, walkedCells: [])
        var chunks = Set<Int>()
        for (feature, count) in walking {
            let id = streets.first { $0.id == streetID(feature: Int(feature)) }!.id
            chunks.formUnion(m.chunkIndicesByStreet[id]!.prefix(count))
        }
        _ = m.markWalked(chunks)
        return ProgressSummary(streets: Dictionary(uniqueKeysWithValues: streets.map { ($0.id, $0) }),
                               matcher: m, completedAt: completedAt)
    }

    @Test("FR-5.1: ways with the same name are one street")
    func groupedByName() {
        let s = summary(walking: [:])
        #expect(s.streets.count == 4)
        let ilica = s.streets.first { $0.name == "Ilica" }!
        #expect(abs(ilica.totalLength - 298) < 0.1)
        #expect(abs(s.totalLength - 595) < 0.1)
        #expect(s.walkedLength == 0)
        #expect(s.fraction == 0)
        #expect(s.startedCount == 0)
        #expect(s.completedCount == 0)
    }

    @Test("FR-5.2: a street is completed at 90 %, not before")
    func completion() {
        // Bakačeva is 99 m in five pieces.
        let fourOfFive = summary(walking: [3: 4]).streets.first { $0.name == "Bakačeva" }!
        #expect(abs(fourOfFive.fraction - 0.8) < 1e-9)
        #expect(!fourOfFive.isCompleted)
        // Ilica is 298 m: 278.2 m walked is 93 %.
        let ilica = summary(walking: [1: 10, 2: 4]).streets.first { $0.name == "Ilica" }!
        #expect(ilica.fraction > 0.9)
        #expect(ilica.isCompleted)
    }

    @Test("FR-5.2: the fraction never exceeds 100 % and an empty street is 0 %")
    func fractionBounds() {
        #expect(StreetProgress(name: "X", totalLength: 100, walkedLength: 150).fraction == 1)
        #expect(StreetProgress(name: "X", totalLength: 0, walkedLength: 0).fraction == 0)
        #expect(StreetProgress(name: "X", totalLength: 0, walkedLength: 10).fraction == 0)
        #expect(!StreetProgress(name: "X", totalLength: 0, walkedLength: 0).isCompleted)
    }

    @Test("FR-5.1: totals and counts")
    func totals() {
        let s = summary(walking: [3: 5, 4: 2])
        #expect(s.startedCount == 2)
        #expect(s.completedCount == 1)
        #expect(abs(s.walkedLength - 138.6) < 0.1)
        #expect(abs(s.fraction - s.walkedLength / s.totalLength) < 1e-9)
        #expect(abs(s.fraction - 138.6 / 595) < 1e-3)
    }

    @Test("FR-5.3: started streets nearest completion first, then untouched by name, then completed newest first")
    func ordering() {
        let s = summary(walking: [1: 10, 2: 5, 3: 5, 4: 1, 5: 3],
                        completedAt: ["Ilica": t0, "Bakačeva": t0 + 100])
        #expect(s.streets.map(\.name) == ["Zagrebačka", "Augusta Šenoe", "Bakačeva", "Ilica"])
        let untouched = summary(walking: [:])
        #expect(untouched.streets.map(\.name) == ["Augusta Šenoe", "Bakačeva", "Ilica", "Zagrebačka"])
    }

    @Test("FR-5.3: a completion date is kept only for completed streets")
    func completionDates() {
        let s = summary(walking: [3: 5, 4: 1], completedAt: ["Bakačeva": t0, "Augusta Šenoe": t0])
        #expect(s.streets.first { $0.name == "Bakačeva" }?.completedAt == t0)
        #expect(s.streets.first { $0.name == "Augusta Šenoe" }?.completedAt == nil)
    }

    @Test("No streets at all")
    func empty() {
        let s = ProgressSummary(streets: [:], matcher: StreetMatcher(streets: [], walkedCells: []))
        #expect(s.streets.isEmpty)
        #expect(s.fraction == 0)
        #expect(s.completedCount == 0)
    }
}

@Suite("Sights (FR-8)")
struct SightTests {
    @Test("FR-8.1: sights by kind", arguments: [
        ("castle", "Stari grad", true), ("museum", "Gradski muzej", true),
        ("theatre", "HNK", true), ("monument", "Grgur Ninski", true),
        ("zoo", "Zoo", true), ("aquarium", "Akvarij", true), ("attraction", "Vidikovac", true),
        ("restaurant", "Pizzeria", false), ("shop", "Konzum", false), ("museum", "", false),
    ])
    func kinds(kind: String, name: String, expected: Bool) {
        #expect(Sight.isSight(kind: kind, name: name) == expected)
    }

    @Test("FR-8.1: places of worship only when the name marks a landmark", arguments: [
        ("Katedrala Uznesenja Blažene Djevice Marije", true),
        ("Bazilika Srca Isusova", true),
        ("Zagrebačka džamija", true),
        ("Sinagoga", true),
        ("ST. STEPHEN'S CATHEDRAL", true),
        ("Crkva sv. Ivana", false),
        ("Kapelica sv. Roka", false),
    ])
    func worship(name: String, expected: Bool) {
        #expect(Sight.isSight(kind: "place_of_worship", name: name) == expected)
    }

    @Test("FR-8.4: the id survives tiny position changes but not moving elsewhere")
    func stableID() {
        let a = Sight(name: "Muzej", kind: "museum", coordinate: Coordinate(lat: 46.30812, lon: 16.33812))
        let b = Sight(name: "Muzej", kind: "museum", coordinate: Coordinate(lat: 46.30813, lon: 16.33811))
        let c = Sight(name: "Muzej", kind: "museum", coordinate: Coordinate(lat: 46.31, lon: 16.34))
        let d = Sight(name: "Galerija", kind: "museum", coordinate: a.coordinate)
        #expect(a.id == b.id)
        #expect(a.id != c.id)
        #expect(a.id != d.id)
    }

    @Test("A name with format characters does not break the id")
    func formatCharacters() {
        let s = Sight(name: "100% %@ Museum", kind: "museum", coordinate: origin)
        #expect(s.id.hasPrefix("100% %@ Museum@"))
    }

    @Test("FR-8.3: unvisited first by distance, then by importance, visited newest first")
    func ordering() {
        func sight(_ name: String, _ kind: String) -> Sight {
            Sight(name: name, kind: kind, coordinate: origin)
        }
        let list = [
            SightProgress(sight: sight("Old visit", "museum"), visitedAt: t0, distance: 10),
            SightProgress(sight: sight("Far", "castle"), visitedAt: nil, distance: 900),
            SightProgress(sight: sight("Near", "monument"), visitedAt: nil, distance: 50),
            SightProgress(sight: sight("New visit", "museum"), visitedAt: t0 + 100, distance: 2000),
        ].sorted(by: SightProgress.isOrderedBefore)
        #expect(list.map(\.sight.name) == ["Near", "Far", "New visit", "Old visit"])

        // Position unknown: notable kinds first, then by name.
        let unknown = [
            SightProgress(sight: sight("B monument", "monument"), visitedAt: nil, distance: nil),
            SightProgress(sight: sight("Castle", "castle"), visitedAt: nil, distance: nil),
            SightProgress(sight: sight("A monument", "monument"), visitedAt: nil, distance: nil),
        ].sorted(by: SightProgress.isOrderedBefore)
        #expect(unknown.map(\.sight.name) == ["Castle", "A monument", "B monument"])
    }
}

@Suite("Neighbourhoods and cities (FR-7)")
struct NeighbourhoodTests {
    let city = Place(name: "Varaždin", kind: "city", coordinate: origin)
    let centar = Place(name: "Centar", kind: "suburb", coordinate: at(0, 0))
    let banfica = Place(name: "Banfica", kind: "suburb", coordinate: at(2000, 0))
    let village = Place(name: "Gojanec", kind: "village", coordinate: at(0, 8000))

    @Test("FR-7.1: a neighbourhood belongs to the nearest city within 10 km")
    func cityAssignment() {
        let farCity = Place(name: "Čakovec", kind: "town", coordinate: at(0, 14_000))
        let lonely = Place(name: "Daleko", kind: "quarter", coordinate: at(0, 25_000))
        let map = NeighbourhoodMap(places: [city, farCity, centar, banfica, lonely], streets: [Street]())
        let byName = Dictionary(uniqueKeysWithValues: map.neighbourhoods.values.map { ($0.name, $0) })
        #expect(byName["Centar"]?.city == "Varaždin")
        #expect(byName["Banfica"]?.city == "Varaždin")
        #expect(byName["Daleko"]?.city == nil)
    }

    @Test("FR-7.2: a city with neighbourhoods is not counted itself; a village is")
    func cityNotCounted() {
        let map = NeighbourhoodMap(places: [city, centar, banfica, village], streets: [Street]())
        let names = Set(map.neighbourhoods.values.map(\.name))
        #expect(names == ["Centar", "Banfica", "Gojanec"])
        let town = NeighbourhoodMap(places: [city, village], streets: [Street]())
        #expect(Set(town.neighbourhoods.values.map(\.name)) == ["Varaždin", "Gojanec"])
    }

    @Test("FR-7.3: each street belongs to the neighbourhood nearest its middle")
    func streetAssignment() {
        let a = street(1, "A", from: (-100, 50), to: (100, 50))
        let b = street(2, "B", from: (1900, 0), to: (2100, 0))
        // The middle point of a two-point street is its second point: (900, 0),
        // which is nearer Centar although the street reaches toward Banfica.
        let c = street(3, "C", from: (1200, 0), to: (900, 0))
        let map = NeighbourhoodMap(places: [city, centar, banfica], streets: [a, b, c])
        let id = { (name: String) in map.neighbourhoods.values.first { $0.name == name }!.id }
        #expect(map.neighbourhoodByStreet[a.id] == id("Centar"))
        #expect(map.neighbourhoodByStreet[b.id] == id("Banfica"))
        #expect(map.neighbourhoodByStreet[c.id] == id("Centar"))
    }

    @Test("FR-7.3: without places streets have no neighbourhood; streets without points are skipped")
    func noPlaces() {
        let empty = Street(id: 9, name: "Empty", kind: "minor", points: [])
        let map = NeighbourhoodMap(places: [], streets: [street(1, "A", from: (0, 0), to: (10, 0)), empty])
        #expect(map.neighbourhoods.isEmpty)
        #expect(map.neighbourhoodByStreet.isEmpty)
        let withPlace = NeighbourhoodMap(places: [centar], streets: [empty])
        #expect(withPlace.neighbourhoodByStreet[9] == nil)
    }

    @Test("The same place read from two tiles is one neighbourhood")
    func duplicates() {
        let map = NeighbourhoodMap(places: [city, centar, centar, banfica], streets: [Street]())
        #expect(map.neighbourhoods.count == 2)
    }

    @Test("FR-7.4: a neighbourhood needs all eight tiles around its streets")
    func missingTiles() {
        let tile = TileKey(z: 14, x: 8935, y: 5784)
        let s = street(1, "A", from: (0, 0), to: (50, 0), tile: tile)
        let map = NeighbourhoodMap(places: [city, centar, banfica], streets: [s])
        let id = map.neighbourhoodByStreet[s.id]!
        #expect(map.missingTiles(for: [id], downloaded: [tile]) == Set(tile.neighbours))
        #expect(map.missingTiles(for: [id], downloaded: Set(tile.neighbours + [tile])).isEmpty)
        #expect(map.missingTiles(for: ["unknown"], downloaded: []).isEmpty)
    }

    func progress(streets: Int, completed: Int, downloaded: Bool) -> NeighbourhoodProgress {
        NeighbourhoodProgress(
            neighbourhood: Neighbourhood(id: UUID().uuidString, name: "N", city: "Varaždin", coordinate: origin),
            streetCount: streets, completedStreetCount: completed,
            totalLength: 100, walkedLength: 100, isFullyDownloaded: downloaded)
    }

    @Test("FR-7.4: completed only when fully downloaded and every street completed")
    func neighbourhoodCompleted() {
        #expect(progress(streets: 3, completed: 3, downloaded: true).isCompleted)
        #expect(!progress(streets: 3, completed: 3, downloaded: false).isCompleted)
        #expect(!progress(streets: 3, completed: 2, downloaded: true).isCompleted)
        #expect(!progress(streets: 0, completed: 0, downloaded: true).isCompleted)
    }

    @Test("FR-7.5: a city needs at least two neighbourhoods, all completed")
    func cityCompleted() {
        let done = progress(streets: 1, completed: 1, downloaded: true)
        let notDone = progress(streets: 2, completed: 1, downloaded: true)
        #expect(CityProgress(name: "V", neighbourhoods: [done, done]).isCompleted)
        #expect(!CityProgress(name: "V", neighbourhoods: [done]).isCompleted)
        #expect(!CityProgress(name: "V", neighbourhoods: [done, notDone]).isCompleted)
        #expect(!CityProgress(name: "V", neighbourhoods: []).isCompleted)
    }

    @Test("FR-7.4, FR-7.5: summary from walked streets, end to end")
    func summary() {
        let tile = TileKey(z: 14, x: 8935, y: 5784)
        let a = street(1, "A", from: (-50, 0), to: (50, 0), tile: tile)
        let b = street(2, "B", from: (1950, 0), to: (2050, 0), tile: tile)
        let streets = [a, b]
        let map = NeighbourhoodMap(places: [city, centar, banfica], streets: streets)
        let m = StreetMatcher(streets: streets, walkedCells: [])
        _ = m.markWalked(Set(m.chunkIndicesByStreet[a.id]!))
        let byID = Dictionary(uniqueKeysWithValues: streets.map { ($0.id, $0) })

        let partial = NeighbourhoodSummary(map: map, streets: byID, matcher: m,
                                           downloadedTiles: Set(tile.neighbours + [tile]))
        #expect(partial.neighbourhoods.filter(\.isCompleted).map(\.neighbourhood.name) == ["Centar"])
        #expect(partial.started.map(\.neighbourhood.name) == ["Centar"])
        #expect(partial.cities.count == 1)
        #expect(partial.cities[0].completedCount == 1)
        #expect(!partial.cities[0].isCompleted)

        // Without the surrounding tiles nothing can be completed.
        let notDownloaded = NeighbourhoodSummary(map: map, streets: byID, matcher: m, downloadedTiles: [tile])
        #expect(notDownloaded.neighbourhoods.allSatisfy { !$0.isCompleted })

        _ = m.markWalked(Set(m.chunkIndicesByStreet[b.id]!))
        let all = NeighbourhoodSummary(map: map, streets: byID, matcher: m,
                                       downloadedTiles: Set(tile.neighbours + [tile]),
                                       completedAt: [NeighbourhoodSummary.cityKey("Varaždin"): t0])
        #expect(all.cities[0].isCompleted)
        #expect(all.cities[0].completedAt == t0)
        #expect(Award(all.cities[0]).id == "city:Varaždin")
        #expect(Award(all.cities[0]).kind == .city)
    }
}
