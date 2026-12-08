import Foundation

/// Downloaded streets and the areas they cover, saved as a JSON file in
/// the app's private Application Support folder.
final class StreetStore {
    private struct Snapshot: Codable {
        var areas: [BoundingBox]
        var streets: [Street]
    }

    private(set) var streets: [Int64: Street] = [:]
    private(set) var areas: [BoundingBox] = []

    private let fileURL: URL

    init(directory: URL = StreetStore.defaultDirectory) {
        fileURL = directory.appendingPathComponent("streets.json")
        load()
    }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Walkaround", isDirectory: true)
    }

    /// True if `coordinate` lies inside a downloaded area, at least
    /// `margin` meters away from its edge.
    func covers(_ coordinate: Coordinate, margin: Double = 0) -> Bool {
        areas.contains { $0.inset(by: margin).contains(coordinate) }
    }

    /// Adds or replaces streets downloaded for `area` and saves to disk.
    func add(_ newStreets: [Street], downloadedFor area: BoundingBox) throws {
        for street in newStreets {
            streets[street.id] = street
        }
        areas.append(area)
        try save()
    }

    func deleteAll() throws {
        streets = [:]
        areas = []
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data)
        else { return }
        areas = snapshot.areas
        streets = Dictionary(snapshot.streets.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
    }

    private func save() throws {
        let snapshot = Snapshot(areas: areas, streets: Array(streets.values))
        let data = try JSONEncoder().encode(snapshot)
        try LocalFile.write(data, to: fileURL)
    }
}

/// Writes app data atomically with file protection. Files stay readable
/// after the first unlock so a walk can be saved while the phone is locked.
enum LocalFile {
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
    }
}
