import Foundation

/// A short piece of a street. Streets are cut into chunks so that partly
/// walked streets fill in gradually.
struct StreetChunk: Hashable {
    let streetID: Int64
    /// Position of the chunk along its street.
    let index: Int
    let start: Coordinate
    let end: Coordinate
    let length: Double
}

enum StreetChunker {
    /// Chunks are at most this long, in meters.
    static let maxChunkLength = 20.0

    /// Cuts a street into consecutive chunks.
    static func chunks(for street: Street) -> [StreetChunk] {
        var result: [StreetChunk] = []
        for (a, b) in zip(street.points, street.points.dropFirst()) {
            let length = Geo.distance(a, b)
            guard length > 0 else { continue }
            let pieces = max(1, Int((length / maxChunkLength).rounded(.up)))
            for piece in 0..<pieces {
                let start = Geo.interpolate(a, b, Double(piece) / Double(pieces))
                let end = Geo.interpolate(a, b, Double(piece + 1) / Double(pieces))
                result.append(StreetChunk(streetID: street.id, index: result.count,
                                          start: start, end: end, length: length / Double(pieces)))
            }
        }
        return result
    }
}

/// Matches walked positions to street chunks and keeps track of which
/// chunks are walked.
final class StreetMatcher {
    /// A chunk counts as walked when a position comes this close, in meters.
    static let matchDistance = 20.0
    /// Gaps between fixes are filled with a sample every this many meters.
    static let sampleSpacing = 8.0
    /// Gaps longer than this (meters, unless the caller allows more, or
    /// seconds) are not filled in: the user may have lost GPS.
    static let maxGapDistance = 80.0
    static let maxGapDuration: TimeInterval = 60
    /// A chunk must run within this angle of the walking direction. This
    /// keeps side streets from filling in at crossings.
    static let maxHeadingDifference = 50.0
    /// Moves shorter than this (meters) are too noisy to give a direction.
    static let minHeadingDistance = 5.0
    /// Both ends of a move must be this close (meters) to a street for
    /// the move to count on it, so a fix wandering off a building toward
    /// the street does not fill it in.
    static let maxStartDistance = 20.0

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    /// Lookup grid cell size in degrees (about 55 m north–south).
    private static let cellSize = 0.0005

    private(set) var chunks: [StreetChunk] = []
    /// Indices into `chunks`, per street, in order along the street.
    private(set) var chunkIndicesByStreet: [Int64: [Int]] = [:]
    /// Indices into `chunks` of the walked chunks.
    private(set) var walkedChunks: Set<Int> = []
    private var grid: [Cell: [Int]] = [:]
    private var previous: (coordinate: Coordinate, time: Date)?

    init<S: Sequence>(streets: S, walkedCells: Set<Int64>) where S.Element == Street {
        rebuild(streets: streets, walkedCells: walkedCells)
    }

    /// Re-cuts all streets into chunks and works out which are walked.
    func rebuild<S: Sequence>(streets: S, walkedCells: Set<Int64>) where S.Element == Street {
        chunks = []
        chunkIndicesByStreet = [:]
        walkedChunks = []
        grid = [:]
        for street in streets {
            var indices: [Int] = []
            for chunk in StreetChunker.chunks(for: street) {
                indices.append(chunks.count)
                insert(chunk)
            }
            chunkIndicesByStreet[street.id] = indices
        }
        for (index, chunk) in chunks.enumerated()
        where WalkGrid.isWalked(from: chunk.start, to: chunk.end, walkedCells: walkedCells) {
            walkedChunks.insert(index)
        }
    }

    /// Forgets the last position, so the next one is not joined to it.
    func resetTrack() {
        previous = nil
    }

    /// Marks chunks as walked and returns the grid cells to save for them.
    func markWalked(_ indices: Set<Int>) -> Set<Int64> {
        walkedChunks.formUnion(indices)
        var cells = Set<Int64>()
        for index in indices {
            cells.formUnion(WalkGrid.cells(from: chunks[index].start, to: chunks[index].end))
        }
        return cells
    }

    /// Returns the indices of all chunks walked by moving to `coordinate`.
    /// - Parameter maxSpeed: a faster move from the previous fix (m/s) is
    ///   taken as a GPS jump: nothing along it counts.
    /// - Parameter maxGapDistance: longer moves are not filled in.
    func match(_ coordinate: Coordinate, at time: Date, maxSpeed: Double = .infinity,
               maxGapDistance: Double = StreetMatcher.maxGapDistance) -> Set<Int> {
        var samples = [coordinate]
        var heading: (x: Double, y: Double)?
        var streetsNearStart = Set<Int64>()
        if let previous {
            let gap = Geo.distance(previous.coordinate, coordinate)
            let duration = time.timeIntervalSince(previous.time)
            let isJump = gap > maxSpeed * max(duration, 1)
            if !isJump, gap <= maxGapDistance, duration >= 0, duration <= Self.maxGapDuration {
                if gap >= Self.minHeadingDistance {
                    heading = Self.vector(from: previous.coordinate, to: coordinate)
                    streetsNearStart = streets(near: previous.coordinate, within: Self.maxStartDistance)
                }
                if gap > Self.sampleSpacing {
                    let steps = Int(gap / Self.sampleSpacing)
                    samples += (1...steps).map {
                        Geo.interpolate(previous.coordinate, coordinate, Double($0) / Double(steps + 1))
                    }
                }
            }
        }
        previous = (coordinate, time)
        // Without a walking direction any nearby street would match,
        // including side streets at a crossing. Wait for the next fix.
        guard let heading else { return [] }

        let minCosine = cos(Self.maxHeadingDifference * .pi / 180)
        var walked = Set<Int>()
        for sample in samples {
            for i in grid[Self.cell(for: sample)] ?? [] {
                let chunk = chunks[i]
                guard streetsNearStart.contains(chunk.streetID),
                      Geo.distance(from: sample, toSegment: chunk.start, chunk.end) <= Self.matchDistance
                else { continue }
                let direction = Self.vector(from: chunk.start, to: chunk.end)
                let dot = heading.x * direction.x + heading.y * direction.y
                let lengths = (heading.x * heading.x + heading.y * heading.y).squareRoot()
                    * (direction.x * direction.x + direction.y * direction.y).squareRoot()
                // Either direction along the street counts.
                guard lengths > 0, abs(dot) / lengths >= minCosine else { continue }
                walked.insert(i)
            }
        }
        return walked
    }

    /// Chunks not walked yet that a line drawn on the map runs along: both
    /// ends and the middle lie within `tolerance` meters of the line (at
    /// most `matchDistance`), and the chunk points the way the line goes,
    /// so streets crossing the line are left alone.
    func chunks(alongDrawn path: [Coordinate], tolerance: Double) -> Set<Int> {
        guard path.count >= 2 else { return [] }
        let tolerance = min(tolerance, Self.matchDistance)
        var candidates = Set<Int>()
        for (a, b) in zip(path, path.dropFirst()) {
            let steps = max(1, Int(Geo.distance(a, b) / Self.sampleSpacing))
            for step in 0...steps {
                let sample = Geo.interpolate(a, b, Double(step) / Double(steps))
                candidates.formUnion(grid[Self.cell(for: sample)] ?? [])
            }
        }
        let minCosine = cos(Self.maxHeadingDifference * .pi / 180)
        var result = Set<Int>()
        for i in candidates where !walkedChunks.contains(i) {
            let chunk = chunks[i]
            let middle = Geo.interpolate(chunk.start, chunk.end, 0.5)
            let (segment, distance) = Self.nearestSegment(to: middle, in: path)
            guard distance <= tolerance,
                  Self.nearestSegment(to: chunk.start, in: path).distance <= tolerance,
                  Self.nearestSegment(to: chunk.end, in: path).distance <= tolerance
            else { continue }
            // A finger wobbles, so the line's direction is taken over a few points.
            let from = path[max(0, segment - 3)]
            let to = path[min(path.count - 1, segment + 4)]
            let heading = Self.vector(from: from, to: to)
            let direction = Self.vector(from: chunk.start, to: chunk.end)
            let dot = heading.x * direction.x + heading.y * direction.y
            let lengths = (heading.x * heading.x + heading.y * heading.y).squareRoot()
                * (direction.x * direction.x + direction.y * direction.y).squareRoot()
            guard lengths > 0, abs(dot) / lengths >= minCosine else { continue }
            result.insert(i)
        }
        return result
    }

    /// Index of the segment of `path` closest to `point`, and its distance in meters.
    private static func nearestSegment(to point: Coordinate, in path: [Coordinate]) -> (index: Int, distance: Double) {
        var best = (index: 0, distance: Double.infinity)
        for i in 0..<(path.count - 1) {
            let distance = Geo.distance(from: point, toSegment: path[i], path[i + 1])
            if distance < best.distance { best = (i, distance) }
        }
        return best
    }

    /// Ids of the streets with a chunk within `distance` meters of `point`.
    private func streets(near point: Coordinate, within distance: Double) -> Set<Int64> {
        var result = Set<Int64>()
        for i in grid[Self.cell(for: point)] ?? [] {
            let chunk = chunks[i]
            if !result.contains(chunk.streetID),
               Geo.distance(from: point, toSegment: chunk.start, chunk.end) <= distance {
                result.insert(chunk.streetID)
            }
        }
        return result
    }

    /// Joins consecutive walked chunks of each street into polylines for drawing.
    func walkedLines() -> [[Coordinate]] {
        lines(for: walkedChunks)
    }

    /// Joins consecutive chunks of each street among `chunkSet` into polylines.
    func lines(for chunkSet: Set<Int>) -> [[Coordinate]] {
        guard !chunkSet.isEmpty else { return [] }
        var lines: [[Coordinate]] = []
        for indices in chunkIndicesByStreet.values {
            var current: [Coordinate] = []
            for index in indices {
                if chunkSet.contains(index) {
                    if current.isEmpty { current.append(chunks[index].start) }
                    current.append(chunks[index].end)
                } else if !current.isEmpty {
                    lines.append(current)
                    current = []
                }
            }
            if !current.isEmpty { lines.append(current) }
        }
        return lines
    }

    /// East/north offset in meters from `a` to `b`.
    private static func vector(from a: Coordinate, to b: Coordinate) -> (x: Double, y: Double) {
        ((b.lon - a.lon) * Geo.metersPerDegreeLon(atLatitude: a.lat), (b.lat - a.lat) * Geo.metersPerDegreeLat)
    }

    private func insert(_ chunk: StreetChunk) {
        let index = chunks.count
        chunks.append(chunk)
        // Register the chunk in every cell within match distance of it.
        let padLat = Self.matchDistance / Geo.metersPerDegreeLat
        let padLon = Self.matchDistance / Geo.metersPerDegreeLon(atLatitude: chunk.start.lat)
        let low = Self.cell(for: Coordinate(lat: min(chunk.start.lat, chunk.end.lat) - padLat,
                                            lon: min(chunk.start.lon, chunk.end.lon) - padLon))
        let high = Self.cell(for: Coordinate(lat: max(chunk.start.lat, chunk.end.lat) + padLat,
                                             lon: max(chunk.start.lon, chunk.end.lon) + padLon))
        for x in low.x...high.x {
            for y in low.y...high.y {
                grid[Cell(x: x, y: y), default: []].append(index)
            }
        }
    }

    private static func cell(for c: Coordinate) -> Cell {
        Cell(x: Int((c.lon / cellSize).rounded(.down)), y: Int((c.lat / cellSize).rounded(.down)))
    }
}
