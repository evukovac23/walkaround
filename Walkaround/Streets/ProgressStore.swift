import Foundation

/// Where streets were walked, saved as JSON in Application Support.
///
/// Only ~5 m grid cells along walked streets are kept (see `WalkGrid`),
/// plus the day each street was completed. The GPS track itself is never
/// written to disk, so the app does not store the route taken.
final class ProgressStore {
    private struct Snapshot: Codable {
        var walkedCells: [Int64]?
        /// Street name to the time it was completed.
        var completedStreets: [String: Date]?
        /// Format before version 0.2: "<OSM way id>:<chunk index>".
        var walkedChunks: [String]?
    }

    private(set) var walkedCells: Set<Int64> = []
    /// When each completed street was completed, by street name.
    private(set) var completedStreets: [String: Date] = [:]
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

    /// Replaces old-format progress with its converted cells.
    func finishMigration(with cells: Set<Int64>) throws {
        walkedCells.formUnion(cells)
        legacyChunkIDs = []
        try save()
    }

    func deleteAll() throws {
        walkedCells = []
        completedStreets = [:]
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
        legacyChunkIDs = snapshot.walkedChunks ?? []
    }

    private func save() throws {
        let data = try JSONEncoder().encode(Snapshot(walkedCells: walkedCells.sorted(), completedStreets: completedStreets))
        try LocalFile.write(data, to: fileURL)
    }
}
