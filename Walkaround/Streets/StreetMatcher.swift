import Foundation

/// A short piece of a street. Streets are cut into chunks so that partly
/// walked streets fill in gradually.
struct StreetChunk: Hashable {
    /// Stable id: "<way id>:<chunk index>".
    let id: String
    let streetID: Int64
    let index: Int
    let start: Coordinate
    let end: Coordinate
    let length: Double
}

enum StreetChunker {
    /// Chunks are at most this long, in meters.
    static let maxChunkLength = 20.0

    /// Cuts a street into consecutive chunks. The result depends only on
    /// the street's geometry, so chunk ids stay the same between launches.
    static func chunks(for street: Street) -> [StreetChunk] {
        var result: [StreetChunk] = []
        for (a, b) in zip(street.points, street.points.dropFirst()) {
            let length = Geo.distance(a, b)
            guard length > 0 else { continue }
            let pieces = max(1, Int((length / maxChunkLength).rounded(.up)))
            for piece in 0..<pieces {
                let start = Geo.interpolate(a, b, Double(piece) / Double(pieces))
                let end = Geo.interpolate(a, b, Double(piece + 1) / Double(pieces))
                let index = result.count
                result.append(StreetChunk(id: "\(street.id):\(index)", streetID: street.id, index: index,
                                          start: start, end: end, length: length / Double(pieces)))
            }
        }
        return result
    }
}

/// Matches walked positions to street chunks.
final class StreetMatcher {
    /// A chunk counts as walked when a position comes this close, in meters.
    static let matchDistance = 20.0
    /// Gaps between fixes are filled with a sample every this many meters.
    static let sampleSpacing = 8.0
    /// Gaps longer than this (meters or seconds) are not filled in:
    /// the user may have taken a tram or lost GPS.
    static let maxGapDistance = 80.0
    static let maxGapDuration: TimeInterval = 60
    /// When the walking direction is known, a chunk must run within this
    /// angle of it. This keeps side streets from filling in at crossings.
    static let maxHeadingDifference = 50.0
    /// Moves shorter than this (meters) are too noisy to give a direction.
    static let minHeadingDistance = 5.0

    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    /// Grid cell size in degrees (about 55 m north–south).
    private static let cellSize = 0.0005

    private(set) var chunksByStreet: [Int64: [StreetChunk]] = [:]
    private var chunks: [StreetChunk] = []
    private var grid: [Cell: [Int]] = [:]
    private var previous: (coordinate: Coordinate, time: Date)?

    init<S: Sequence>(streets: S) where S.Element == Street {
        rebuild(streets: streets)
    }

    func rebuild<S: Sequence>(streets: S) where S.Element == Street {
        chunksByStreet = [:]
        chunks = []
        grid = [:]
        for street in streets {
            let streetChunks = StreetChunker.chunks(for: street)
            chunksByStreet[street.id] = streetChunks
            for chunk in streetChunks {
                insert(chunk)
            }
        }
    }

    /// Forgets the last position, so the next one is not joined to it.
    func resetTrack() {
        previous = nil
    }

    /// Returns the ids of all chunks walked by moving to `coordinate`.
    func match(_ coordinate: Coordinate, at time: Date) -> Set<String> {
        var samples = [coordinate]
        var heading: (x: Double, y: Double)?
        if let previous {
            let gap = Geo.distance(previous.coordinate, coordinate)
            let duration = time.timeIntervalSince(previous.time)
            if gap <= Self.maxGapDistance, duration >= 0, duration <= Self.maxGapDuration {
                if gap >= Self.minHeadingDistance {
                    heading = Self.vector(from: previous.coordinate, to: coordinate)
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

        let minCosine = cos(Self.maxHeadingDifference * .pi / 180)
        var walked = Set<String>()
        for sample in samples {
            for i in grid[Self.cell(for: sample)] ?? [] {
                let chunk = chunks[i]
                guard Geo.distance(from: sample, toSegment: chunk.start, chunk.end) <= Self.matchDistance
                else { continue }
                if let heading {
                    let direction = Self.vector(from: chunk.start, to: chunk.end)
                    let dot = heading.x * direction.x + heading.y * direction.y
                    let lengths = (heading.x * heading.x + heading.y * heading.y).squareRoot()
                        * (direction.x * direction.x + direction.y * direction.y).squareRoot()
                    // Either direction along the street counts.
                    guard lengths > 0, abs(dot) / lengths >= minCosine else { continue }
                }
                walked.insert(chunk.id)
            }
        }
        return walked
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

extension StreetMatcher {
    /// Joins consecutive walked chunks of each street into polylines for drawing.
    func walkedLines(_ walked: Set<String>) -> [[Coordinate]] {
        var lines: [[Coordinate]] = []
        for streetChunks in chunksByStreet.values {
            var current: [Coordinate] = []
            for chunk in streetChunks {
                if walked.contains(chunk.id) {
                    if current.isEmpty { current.append(chunk.start) }
                    current.append(chunk.end)
                } else if !current.isEmpty {
                    lines.append(current)
                    current = []
                }
            }
            if !current.isEmpty { lines.append(current) }
        }
        return lines
    }
}
