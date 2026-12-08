import Foundation

/// A neighbourhood of a city, or a village or town without
/// neighbourhoods of its own.
struct Neighbourhood: Identifiable, Hashable {
    /// The name and rounded position: stable however many tiles are on
    /// the device, unlike the city, which is only known once its tile is.
    let id: String
    let name: String
    /// The city or town the neighbourhood belongs to.
    let city: String?
    let coordinate: Coordinate
}

/// Divides the downloaded streets into neighbourhoods.
///
/// The map tiles give each neighbourhood as a point with a name but not
/// its outline, so every street belongs to the neighbourhood whose point
/// is nearest to the street's middle.
struct NeighbourhoodMap {
    /// Place classes that are parts of a city.
    static let neighbourhoodKinds: Set<String> = ["suburb", "quarter"]
    /// A neighbourhood belongs to the nearest city or town this close.
    static let maxCityDistance = 10_000.0

    private(set) var neighbourhoods: [String: Neighbourhood] = [:]
    /// Neighbourhood id for each street id.
    private(set) var neighbourhoodByStreet: [Int64: String] = [:]
    /// Tiles holding each neighbourhood's streets.
    private(set) var tilesByNeighbourhood: [String: Set<TileKey>] = [:]

    init() {}

    init(places: [Place], streets: some Collection<Street>) {
        let cities = places.filter { $0.kind == "city" || $0.kind == "town" }
        var candidates: [Neighbourhood] = []
        for place in places where Self.neighbourhoodKinds.contains(place.kind) {
            let city = cities
                .map { ($0, Geo.distance($0.coordinate, place.coordinate)) }
                .filter { $0.1 <= Self.maxCityDistance }
                .min { $0.1 < $1.1 }?.0
            candidates.append(Neighbourhood(id: Self.id(place), name: place.name, city: city?.name,
                                            coordinate: place.coordinate))
        }
        let citiesWithNeighbourhoods = Set(candidates.compactMap(\.city))
        for place in places where !Self.neighbourhoodKinds.contains(place.kind) {
            // A city divided into neighbourhoods is covered by them.
            if citiesWithNeighbourhoods.contains(place.name) { continue }
            candidates.append(Neighbourhood(id: Self.id(place), name: place.name, city: nil,
                                            coordinate: place.coordinate))
        }
        for candidate in candidates where neighbourhoods[candidate.id] == nil {
            neighbourhoods[candidate.id] = candidate
        }
        let unique = Array(neighbourhoods.values)
        guard !unique.isEmpty else { return }

        for street in streets where !street.points.isEmpty {
            let middle = street.points[street.points.count / 2]
            var best = unique[0]
            var bestDistance = Double.infinity
            for neighbourhood in unique {
                let distance = Geo.distance(middle, neighbourhood.coordinate)
                if distance < bestDistance {
                    best = neighbourhood
                    bestDistance = distance
                }
            }
            neighbourhoodByStreet[street.id] = best.id
            tilesByNeighbourhood[best.id, default: []].insert(street.tile)
        }
    }

    static func id(_ place: Place) -> String {
        String(format: "%@@%.3f,%.3f", place.name, place.coordinate.lat, place.coordinate.lon)
    }

    /// Ids of a city's neighbourhoods.
    func neighbourhoodIDs(inCity city: String) -> [String] {
        neighbourhoods.values.filter { $0.city == city }.map(\.id)
    }

    /// Tiles that must still be downloaded to know all streets of these
    /// neighbourhoods: the tiles around every tile that holds one of them.
    func missingTiles(for ids: some Sequence<String>, downloaded: Set<TileKey>) -> Set<TileKey> {
        var missing = Set<TileKey>()
        for id in ids {
            for tile in tilesByNeighbourhood[id] ?? [] {
                missing.formUnion(tile.neighbours.filter { !downloaded.contains($0) })
            }
        }
        return missing
    }
}

/// How much of one neighbourhood has been walked.
struct NeighbourhoodProgress: Identifiable, Hashable {
    var id: String { neighbourhood.id }
    let neighbourhood: Neighbourhood
    let streetCount: Int
    let completedStreetCount: Int
    let totalLength: Double
    let walkedLength: Double
    /// All tiles around the neighbourhood are on the device, so no street is missing.
    let isFullyDownloaded: Bool
    var completedAt: Date?

    var fraction: Double { totalLength > 0 ? min(1, walkedLength / totalLength) : 0 }

    /// Every street in the neighbourhood is completed.
    var isCompleted: Bool {
        isFullyDownloaded && streetCount > 0 && completedStreetCount == streetCount
    }
}

/// How many of a city's neighbourhoods are completed.
struct CityProgress: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let neighbourhoods: [NeighbourhoodProgress]
    var completedAt: Date?

    var completedCount: Int { neighbourhoods.filter(\.isCompleted).count }
    var totalLength: Double { neighbourhoods.reduce(0) { $0 + $1.totalLength } }
    var walkedLength: Double { neighbourhoods.reduce(0) { $0 + $1.walkedLength } }
    var fraction: Double { totalLength > 0 ? min(1, walkedLength / totalLength) : 0 }
    var streetCount: Int { neighbourhoods.reduce(0) { $0 + $1.streetCount } }

    var isCompleted: Bool {
        neighbourhoods.count >= 2 && neighbourhoods.allSatisfy(\.isCompleted)
    }
}

/// Progress in every neighbourhood and city that has streets on the device.
struct NeighbourhoodSummary {
    let neighbourhoods: [NeighbourhoodProgress]
    let cities: [CityProgress]

    /// Neighbourhoods with some walking done, ordered like the street list.
    var started: [NeighbourhoodProgress] {
        neighbourhoods.filter { $0.walkedLength > 0 }
    }

    /// - Parameter completedAt: when each neighbourhood (by id) and each
    ///   city (by "city:" + name) was completed.
    init(map: NeighbourhoodMap, streets: [Int64: Street], matcher: StreetMatcher,
         downloadedTiles: Set<TileKey>, completedAt: [String: Date] = [:]) {
        // Total and walked length of each street name in each neighbourhood.
        var lengths: [String: [String: (total: Double, walked: Double)]] = [:]
        for (streetID, indices) in matcher.chunkIndicesByStreet {
            guard let id = map.neighbourhoodByStreet[streetID], let name = streets[streetID]?.name else { continue }
            var entry = lengths[id, default: [:]][name] ?? (0, 0)
            for index in indices {
                let length = matcher.chunks[index].length
                entry.total += length
                if matcher.walkedChunks.contains(index) { entry.walked += length }
            }
            lengths[id, default: [:]][name] = entry
        }

        var neighbourhoods: [NeighbourhoodProgress] = []
        for (id, byName) in lengths {
            guard let neighbourhood = map.neighbourhoods[id] else { continue }
            let completed = byName.values.filter {
                $0.total > 0 && $0.walked / $0.total >= ProgressSummary.completedFraction
            }
            var progress = NeighbourhoodProgress(
                neighbourhood: neighbourhood,
                streetCount: byName.count,
                completedStreetCount: completed.count,
                totalLength: byName.values.reduce(0) { $0 + $1.total },
                walkedLength: byName.values.reduce(0) { $0 + $1.walked },
                isFullyDownloaded: map.missingTiles(for: [id], downloaded: downloadedTiles).isEmpty
            )
            if progress.isCompleted { progress.completedAt = completedAt[id] }
            neighbourhoods.append(progress)
        }
        self.neighbourhoods = neighbourhoods.sorted(by: Self.isOrderedBefore)

        let byCity = Dictionary(grouping: neighbourhoods.filter { $0.neighbourhood.city != nil },
                                by: { $0.neighbourhood.city! })
        cities = byCity
            .map { name, parts in
                var city = CityProgress(name: name, neighbourhoods: parts.sorted(by: Self.isOrderedBefore))
                if city.isCompleted { city.completedAt = completedAt[Self.cityKey(name)] }
                return city
            }
            .sorted { $0.walkedLength > $1.walkedLength }
    }

    static func cityKey(_ name: String) -> String { "city:\(name)" }

    /// Started neighbourhoods closest to completion first, then the rest
    /// by name, then completed ones, most recent first.
    static func isOrderedBefore(_ a: NeighbourhoodProgress, _ b: NeighbourhoodProgress) -> Bool {
        func group(_ n: NeighbourhoodProgress) -> Int {
            n.isCompleted ? 2 : (n.walkedLength > 0 ? 0 : 1)
        }
        let (groupA, groupB) = (group(a), group(b))
        if groupA != groupB { return groupA < groupB }
        switch groupA {
        case 0 where a.fraction != b.fraction:
            return a.fraction > b.fraction
        case 2 where a.completedAt != b.completedAt:
            return (a.completedAt ?? .distantPast) > (b.completedAt ?? .distantPast)
        default:
            return a.neighbourhood.name.localizedStandardCompare(b.neighbourhood.name) == .orderedAscending
        }
    }
}

/// A completed neighbourhood or city.
struct Award: Identifiable, Hashable {
    enum Kind {
        case neighbourhood
        case city
    }

    let id: String
    let kind: Kind
    let name: String
    /// The city a neighbourhood belongs to.
    let city: String?
    let streetCount: Int
    let length: Double
    let date: Date

    init(_ progress: NeighbourhoodProgress) {
        id = progress.id
        kind = .neighbourhood
        name = progress.neighbourhood.name
        city = progress.neighbourhood.city
        streetCount = progress.streetCount
        length = progress.totalLength
        date = progress.completedAt ?? .now
    }

    init(_ progress: CityProgress) {
        id = NeighbourhoodSummary.cityKey(progress.name)
        kind = .city
        name = progress.name
        city = nil
        streetCount = progress.streetCount
        length = progress.totalLength
        date = progress.completedAt ?? .now
    }
}
