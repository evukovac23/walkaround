import Foundation

/// Where streets were walked, saved as JSON in Application Support.
///
/// Only ~5 m grid cells along walked streets are kept (see `WalkGrid`),
/// plus the day each street, neighbourhood and city was completed and
/// each sight first visited. The GPS track itself is never
/// written to disk, so the app does not store the route taken.
final class ProgressStore {
    private struct Snapshot: Codable {
        var walkedCells: [Int64]?
        /// Street name to the time it was completed.
        var completedStreets: [String: Date]?
        /// Neighbourhood id, or "city:" + city name, to the time it was completed.
        var completedNeighbourhoods: [String: Date]?
        /// Sight id to the time it was first visited.
        var visitedSights: [String: Date]?
        /// Format before version 0.2: "<OSM way id>:<chunk index>".
        var walkedChunks: [String]?
    }

    private(set) var walkedCells: Set<Int64> = []
    /// When each completed street was completed, by street name.
    private(set) var completedStreets: [String: Date] = [:]
    /// When each completed neighbourhood and city was completed.
    private(set) var completedNeighbourhoods: [String: Date] = [:]
    /// When each visited sight was first visited, by sight id.
    private(set) var visitedSights: [String: Date] = [:]
    /// Progress saved in the old format, waiting to be converted.
    private(set) var legacyChunkIDs: [String] = []

    private let fileURL: URL

    init(directory: URL = StreetStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("progress.json")
        load()
    }

    /// Adds cells and saves. Returns false when nothing was new.
    @discardableResult
    func add(_ cells: Set<Int64>) throws -> Bool {
        let new = cells.subtracting(walkedCells)
        guard !new.isEmpty else { return false }
        walkedCells.formUnion(new)
        try save()
        return true
    }

    /// Saves the completion time of streets that do not have one yet.
    func markCompleted(_ names: some Sequence<String>, at date: Date = .now) throws {
        var changed = false
        for name in names where completedStreets[name] == nil {
            completedStreets[name] = date
            changed = true
        }
        if changed { try save() }
    }

    /// Forgets walked cells and a street's completion time, and saves.
    func remove(_ cells: Set<Int64>, completedStreet name: String) throws {
        walkedCells.subtract(cells)
        completedStreets[name] = nil
        try save()
    }

    /// Saves the first visit of a sight. Returns false if it was visited before.
    @discardableResult
    func markVisited(_ sightID: String, at date: Date = .now) throws -> Bool {
        guard visitedSights[sightID] == nil else { return false }
        visitedSights[sightID] = date
        try save()
        return true
    }

    /// Saves the completion time of neighbourhoods and cities. Returns
    /// the ones that were not completed before.
    func markNeighbourhoodsCompleted(_ keys: some Sequence<String>, at date: Date = .now) throws -> [String] {
        var new: [String] = []
        for key in keys where completedNeighbourhoods[key] == nil {
            completedNeighbourhoods[key] = date
            new.append(key)
        }
        if !new.isEmpty { try save() }
        return new
    }

    /// Replaces old-format progress with its converted cells.
    func finishMigration(with cells: Set<Int64>) throws {
        walkedCells.formUnion(cells)
        legacyChunkIDs = []
        try save()
    }

    /// The saved progress as a file the user can keep outside the app.
    func exportData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(snapshot())
    }

    /// Adds progress from an exported file to what is already saved.
    /// Nothing is lost: cells are united and the earliest date wins.
    func merge(exported data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let imported = try? decoder.decode(Snapshot.self, from: data),
              imported.walkedCells != nil
        else { throw ImportError.notProgressFile }
        walkedCells.formUnion(imported.walkedCells ?? [])
        completedStreets.merge(imported.completedStreets ?? [:], uniquingKeysWith: min)
        completedNeighbourhoods.merge(imported.completedNeighbourhoods ?? [:], uniquingKeysWith: min)
        visitedSights.merge(imported.visitedSights ?? [:], uniquingKeysWith: min)
        try save()
    }

    enum ImportError: LocalizedError {
        case notProgressFile
        var errorDescription: String? { "This is not a Walkaround progress file." }
    }

    func deleteAll() throws {
        walkedCells = []
        completedStreets = [:]
        completedNeighbourhoods = [:]
        visitedSights = [:]
        legacyChunkIDs = []
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        walkedCells = Set(snapshot.walkedCells ?? [])
        completedStreets = snapshot.completedStreets ?? [:]
        completedNeighbourhoods = snapshot.completedNeighbourhoods ?? [:]
        visitedSights = snapshot.visitedSights ?? [:]
        legacyChunkIDs = snapshot.walkedChunks ?? []
    }

    private func snapshot() -> Snapshot {
        Snapshot(walkedCells: walkedCells.sorted(),
                 completedStreets: completedStreets,
                 completedNeighbourhoods: completedNeighbourhoods,
                 visitedSights: visitedSights)
    }

    private func save() throws {
        let data = try JSONEncoder().encode(snapshot())
        try LocalFile.write(data, to: fileURL)
    }
}
