import Foundation
import Testing
@testable import Walkaround

@Suite("Street chunks (FR-3.1)")
struct StreetChunkerTests {
    @Test("A street is cut into pieces of at most 20 m that add up to its length",
          arguments: [5.0, 20, 45, 100, 333])
    func chunkLengths(length: Double) {
        let s = street(1, "A", from: (0, 0), to: (length, 0))
        let chunks = StreetChunker.chunks(for: s)
        // Exact multiples of 20 m may get one piece more from rounding.
        let minimum = Int((length / 20).rounded(.up))
        #expect(chunks.count == minimum || chunks.count == minimum + 1)
        #expect(chunks.count == Int((s.length / StreetChunker.maxChunkLength).rounded(.up)))
        #expect(chunks.allSatisfy { $0.length <= StreetChunker.maxChunkLength + 1e-9 })
        #expect(abs(chunks.reduce(0) { $0 + $1.length } - s.length) < 1e-6)
        #expect(chunks.map(\.index) == Array(0..<chunks.count))
        // Consecutive pieces join up.
        for (a, b) in zip(chunks, chunks.dropFirst()) {
            #expect(Geo.distance(a.end, b.start) < 1e-6)
        }
    }

    @Test("Repeated points are skipped; streets with fewer than two points have no pieces")
    func degenerate() {
        let p = origin
        let repeated = Street(id: 1, name: "A", kind: "minor", points: [p, p, at(10, 0), at(10, 0)])
        #expect(StreetChunker.chunks(for: repeated).count == 1)
        #expect(StreetChunker.chunks(for: Street(id: 2, name: "B", kind: "minor", points: [p])).isEmpty)
        #expect(StreetChunker.chunks(for: Street(id: 3, name: "C", kind: "minor", points: [])).isEmpty)
        #expect(StreetChunker.chunks(for: Street(id: 4, name: "D", kind: "minor", points: [p, p])).isEmpty)
    }
}

@Suite("Matching a walk to streets (FR-3)")
struct StreetMatcherTests {
    /// An east–west main street 200 m long, and a north–south side street
    /// crossing it in the middle.
    let main = street(1, "Main", from: (0, 0), to: (200, 0))
    let side = street(2, "Side", from: (100, -100), to: (100, 100))

    func matcher(_ streets: [Street]? = nil, cells: Set<Int64> = []) -> StreetMatcher {
        StreetMatcher(streets: streets ?? [main, side], walkedCells: cells)
    }

    func streetIDs(_ m: StreetMatcher, _ chunks: Set<Int>) -> Set<Int64> {
        Set(chunks.map { m.chunks[$0].streetID })
    }

    @Test("FR-3.3: the first fix fills nothing; the second, along the street, does")
    func firstFix() {
        let m = matcher()
        #expect(m.match(at(20, 2), at: t0).isEmpty)
        let walked = m.match(at(35, 2), at: t0 + 10)
        #expect(!walked.isEmpty)
        #expect(streetIDs(m, walked) == [main.id])
    }

    @Test("FR-3.3: a move shorter than 5 m gives no direction")
    func tinyMove() {
        let m = matcher()
        _ = m.match(at(20, 0), at: t0)
        #expect(m.match(at(24, 0), at: t0 + 3).isEmpty)
    }

    @Test("FR-3.2: walking either way along the street counts")
    func bothDirections() {
        let m = matcher()
        _ = m.match(at(60, 0), at: t0)
        #expect(streetIDs(m, m.match(at(40, 0), at: t0 + 15)) == [main.id])
    }

    @Test("FR-3.4: walking through a crossing does not fill the side street")
    func crossing() {
        let m = matcher()
        var walked = Set<Int>()
        for (i, x) in stride(from: 60.0, through: 140, by: 10).enumerated() {
            walked.formUnion(m.match(at(x, 1), at: t0 + Double(i) * 8))
        }
        #expect(streetIDs(m, walked) == [main.id])
    }

    @Test("FR-3.4: turning into the side street fills it")
    func turning() {
        let m = matcher()
        var walked = Set<Int>()
        for (i, y) in stride(from: 10.0, through: 80, by: 10).enumerated() {
            walked.formUnion(m.match(at(100, y), at: t0 + Double(i) * 8))
        }
        #expect(streetIDs(m, walked) == [side.id])
    }

    @Test("FR-3.2: walking parallel 30 m away fills nothing")
    func parallel() {
        let m = matcher([main])
        _ = m.match(at(20, 30), at: t0)
        #expect(m.match(at(40, 30), at: t0 + 15).isEmpty)
    }

    @Test("FR-3.5: a move starting more than 20 m from the street does not count on it")
    func startFarAway() {
        let m = matcher([main])
        _ = m.match(at(0, 25), at: t0)
        #expect(m.match(at(30, 5), at: t0 + 20).isEmpty)

        let near = matcher([main])
        _ = near.match(at(0, 15), at: t0)
        #expect(!near.match(at(30, 5), at: t0 + 20).isEmpty)
    }

    @Test("FR-3.6: a gap up to the limit is filled in along its whole length")
    func gapFilled() {
        let m = matcher([main])
        _ = m.match(at(10, 0), at: t0)
        let walked = m.match(at(80, 0), at: t0 + 50)
        // Every piece between 10 m and 80 m (pieces of 20 m), and nothing
        // beyond the 20 m match distance past the end.
        #expect(walked.isSuperset(of: 0...3))
        #expect(walked.allSatisfy { $0 <= 5 })
    }

    @Test("FR-3.6, FR-2.8: a gap longer than allowed is not filled in")
    func gapTooLong() {
        let m = matcher([main])
        _ = m.match(at(0, 0), at: t0)
        #expect(m.match(at(100, 0), at: t0 + 50).isEmpty)
        // The same gap on a bike, which allows 150 m, is filled.
        let bike = matcher([main])
        _ = bike.match(at(0, 0), at: t0)
        #expect(!bike.match(at(100, 0), at: t0 + 10, maxGapDistance: TravelMode.cycling.maxGapDistance).isEmpty)
    }

    @Test("FR-3.6: more than 60 s between fixes is not joined")
    func gapTooSlow() {
        let m = matcher([main])
        _ = m.match(at(10, 0), at: t0)
        #expect(m.match(at(30, 0), at: t0 + 61).isEmpty)
    }

    @Test("FR-3.6: a fix older than the previous one fills nothing")
    func backwardsInTime() {
        let m = matcher([main])
        _ = m.match(at(10, 0), at: t0)
        #expect(m.match(at(30, 0), at: t0 - 5).isEmpty)
    }

    @Test("FR-2.8: a move faster than plausible is a GPS jump")
    func jump() {
        let m = matcher([main])
        _ = m.match(at(10, 0), at: t0)
        // 60 m in 2 s is 30 m/s, far beyond running.
        #expect(m.match(at(70, 0), at: t0 + 2, maxSpeed: TravelMode.walking.maxPlausibleSpeed).isEmpty)
        // Two fixes at the same time: the move counts as taking 1 s.
        let same = matcher([main])
        _ = same.match(at(10, 0), at: t0)
        #expect(same.match(at(17, 0), at: t0, maxSpeed: TravelMode.walking.maxPlausibleSpeed).isEmpty)
    }

    @Test("FR-3.7: after resetTrack the next fix is not joined to the earlier one")
    func reset() {
        let m = matcher([main])
        _ = m.match(at(10, 0), at: t0)
        m.resetTrack()
        #expect(m.match(at(30, 0), at: t0 + 10).isEmpty)
        #expect(!m.match(at(45, 0), at: t0 + 20).isEmpty)
    }

    @Test("No streets: matching and drawing do nothing and do not crash")
    func noStreets() {
        let m = StreetMatcher(streets: [], walkedCells: [])
        _ = m.match(origin, at: t0)
        #expect(m.match(at(20, 0), at: t0 + 10).isEmpty)
        #expect(m.chunks(alongDrawn: [origin, at(50, 0)], tolerance: 10).isEmpty)
        #expect(m.walkedLines().isEmpty)
        #expect(m.markWalked([]).isEmpty)
    }

    @Test("FR-4.1: walked pieces survive saving as cells and rebuilding")
    func persistenceRoundTrip() {
        let m = matcher()
        let chosen: Set<Int> = [0, 1, 2, 7]
        let cells = m.markWalked(chosen)
        let reloaded = matcher(cells: cells)
        #expect(reloaded.walkedChunks.isSuperset(of: chosen))
        // Nothing on the crossing street came along.
        #expect(streetIDs(reloaded, reloaded.walkedChunks) == [main.id])
    }

    @Test("FR-4.1: progress survives map data where the street's points moved slightly")
    func mapDataUpdate() {
        let m = matcher([main])
        let cells = m.markWalked(Set(m.chunks.indices))
        let redrawn = street(1, "Main", from: (0, 2), to: (200, 2))
        let reloaded = StreetMatcher(streets: [redrawn], walkedCells: cells)
        #expect(reloaded.walkedChunks.count == reloaded.chunks.count)
    }

    @Test("FR-4.3: matching works in the southern and western hemispheres")
    func otherHemispheres() {
        let santiago = Coordinate(lat: -33.45, lon: -70.66)
        let s = street(1, "Alameda", from: (0, 0), to: (200, 0), base: santiago)
        let m = StreetMatcher(streets: [s], walkedCells: [])
        _ = m.match(at(20, 3, from: santiago), at: t0)
        let walked = m.match(at(50, 3, from: santiago), at: t0 + 20)
        #expect(!walked.isEmpty)
        let reloaded = StreetMatcher(streets: [s], walkedCells: m.markWalked(walked))
        #expect(reloaded.walkedChunks.isSuperset(of: walked))
    }

    @Test("FR-3.9: consecutive walked pieces join into one line per stretch")
    func lines() {
        let m = matcher([main])
        _ = m.markWalked([0, 1, 3])
        let lines = m.walkedLines()
        #expect(lines.count == 2)
        #expect(lines.map(\.count).sorted() == [2, 3])
    }

    // MARK: Drawing

    @Test("FR-6.2: a line drawn along a street fills it, not the street crossing it")
    func drawAlong() {
        let m = matcher()
        let path = stride(from: 0.0, through: 200, by: 10).map { at($0, 3) }
        let drawn = m.chunks(alongDrawn: path, tolerance: 10)
        #expect(streetIDs(m, drawn) == [main.id])
        #expect(drawn.count == m.chunkIndicesByStreet[main.id]?.count)
    }

    @Test("FR-6.2: the tolerance is capped at 20 m")
    func drawToleranceCap() {
        let m = matcher([main])
        let path = [at(0, 30), at(200, 30)]
        #expect(m.chunks(alongDrawn: path, tolerance: 500).isEmpty)
        #expect(!m.chunks(alongDrawn: [at(0, 15), at(200, 15)], tolerance: 500).isEmpty)
    }

    @Test("FR-6.2: pieces already walked are left out")
    func drawSkipsWalked() {
        let m = matcher([main])
        _ = m.markWalked([0, 1])
        let drawn = m.chunks(alongDrawn: [at(0, 0), at(200, 0)], tolerance: 10)
        #expect(drawn.isDisjoint(with: [0, 1]))
        #expect(!drawn.isEmpty)
    }

    @Test("FR-6.3: a line with fewer than two points draws nothing")
    func drawTooShort() {
        let m = matcher()
        #expect(m.chunks(alongDrawn: [], tolerance: 10).isEmpty)
        #expect(m.chunks(alongDrawn: [at(50, 0)], tolerance: 10).isEmpty)
    }

    @Test("FR-6.2: a short tap-like line on a street fills at most the pieces under it")
    func drawShort() {
        let m = matcher([main])
        let drawn = m.chunks(alongDrawn: [at(40, 0), at(41, 0)], tolerance: 10)
        // A 20 m piece is not within 10 m of a 1 m line at both ends.
        #expect(drawn.isEmpty)
    }
}
