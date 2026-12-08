import Foundation

/// A fixed grid of small squares on the ground (about 5 m), used to
/// remember where streets were walked.
///
/// Progress is saved as grid cells rather than ids from a map source, so
/// it survives map data updates: a street piece counts as walked when
/// most of its points fall in, or next to, a walked cell.
enum WalkGrid {
    /// Cell size in degrees: about 5.6 m north–south, and 5.5 m east–west
    /// at 45° latitude.
    static let latStep = 0.00005
    static let lonStep = 0.00007
    /// Street pieces are sampled every this many meters.
    static let sampleSpacing = 5.0
    /// A street piece is walked when at least this share of its samples is.
    static let walkedShare = 0.75

    /// Packs the cell containing `c` into one integer: row in the high
    /// 32 bits, column in the low 32 bits.
    static func cell(_ c: Coordinate) -> Int64 {
        let row = Int64((c.lat / latStep).rounded(.down))
        let column = Int64((c.lon / lonStep).rounded(.down))
        return (row << 32) | (column & 0xFFFF_FFFF)
    }

    /// The cell and its eight neighbors.
    static func neighborhood(_ cell: Int64) -> [Int64] {
        let row = cell >> 32
        let column = Int64(Int32(truncatingIfNeeded: cell))
        var result: [Int64] = []
        result.reserveCapacity(9)
        for dr in -1...1 {
            for dc in -1...1 {
                result.append(((row + Int64(dr)) << 32) | ((column + Int64(dc)) & 0xFFFF_FFFF))
            }
        }
        return result
    }

    /// Points every `sampleSpacing` meters from `start` to `end`, both included.
    static func samples(from start: Coordinate, to end: Coordinate) -> [Coordinate] {
        let length = Geo.distance(start, end)
        let steps = max(1, Int((length / sampleSpacing).rounded(.up)))
        return (0...steps).map { Geo.interpolate(start, end, Double($0) / Double(steps)) }
    }

    /// The cells under a street piece.
    static func cells(from start: Coordinate, to end: Coordinate) -> Set<Int64> {
        Set(samples(from: start, to: end).map(cell))
    }

    /// Whether a street piece is covered by `walkedCells`.
    static func isWalked(from start: Coordinate, to end: Coordinate, walkedCells: Set<Int64>) -> Bool {
        guard !walkedCells.isEmpty else { return false }
        let points = samples(from: start, to: end)
        let hits = points.filter { point in
            neighborhood(cell(point)).contains(where: walkedCells.contains)
        }.count
        return Double(hits) >= walkedShare * Double(points.count)
    }
}
