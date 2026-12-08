import Foundation

/// The walked street chunks, saved as JSON in Application Support.
///
/// Only chunk ids are kept. The GPS track itself is never written to
/// disk, so the app does not store where or when the user walked.
final class ProgressStore {
    private struct Snapshot: Codable {
        var walkedChunks: [String]
    }

    private(set) var walkedChunks: Set<String> = []

    private let fileURL: URL

    init(directory: URL = StreetStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("progress.json")
        load()
    }

    /// Adds chunk ids and returns the ones that were not walked before.
    @discardableResult
    func add(_ chunkIDs: Set<String>) throws -> Set<String> {
        let new = chunkIDs.subtracting(walkedChunks)
        guard !new.isEmpty else { return [] }
        walkedChunks.formUnion(new)
        try save()
        return new
    }

    func deleteAll() throws {
        walkedChunks = []
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        walkedChunks = Set(snapshot.walkedChunks)
    }

    private func save() throws {
        let data = try JSONEncoder().encode(Snapshot(walkedChunks: walkedChunks.sorted()))
        try LocalFile.write(data, to: fileURL)
    }
}
