import CoreLocation
import Foundation
import Observation

/// Ties together location tracking, street downloads and local storage.
@MainActor
@Observable
final class AppModel {
    /// Street tiles are downloaded so that everything within this many
    /// meters of the user is covered.
    static let downloadMargin: Double = 300
    /// Failed downloads (e.g. no network) are retried with exponential
    /// backoff: 15 s, 30 s, 1 min, … up to 5 min.
    static func retryDelay(afterFailures failures: Int) -> TimeInterval {
        min(300, 15 * pow(2, Double(max(0, failures - 1))))
    }

    let tracker = LocationTracker()

    private(set) var streets: [Street] = []
    /// Changes whenever `streets` changes, so the map redraws only then.
    private(set) var streetsVersion = 0
    /// Walked parts of streets, as lines to draw.
    private(set) var walkedLines: [[Coordinate]] = []
    /// Changes whenever `walkedLines` changes.
    private(set) var walkedVersion = 0
    private(set) var isDownloading = false
    /// A download failed and another attempt is scheduled.
    private(set) var isWaitingForStreetServer = false
    /// How the user is moving right now, while a walk is recorded.
    private(set) var currentMode: TravelMode?
    var errorMessage: String?

    /// Whether streets ridden by bike count. Walking always counts.
    var countsCycling = UserDefaults.standard.bool(forKey: "countsCycling") {
        didSet { UserDefaults.standard.set(countsCycling, forKey: "countsCycling") }
    }
    /// Whether streets driven by car (or bus, tram) count.
    var countsDriving = UserDefaults.standard.bool(forKey: "countsDriving") {
        didSet { UserDefaults.standard.set(countsDriving, forKey: "countsDriving") }
    }

    @ObservationIgnored private let streetStore = StreetStore()
    @ObservationIgnored private let progressStore = ProgressStore()
    @ObservationIgnored private let matcher: StreetMatcher
    @ObservationIgnored private let tileClient = StreetTileClient()
    @ObservationIgnored private let motion = MotionActivityDetector()
    /// Fixes waiting for their travel mode to be worked out.
    @ObservationIgnored private var pendingLocations: [CLLocation] = []
    @ObservationIgnored private var isProcessingLocations = false
    @ObservationIgnored private var failedDownloads = 0
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    /// Positions of the current walk, kept in memory only so they can be
    /// matched again once the streets around them have been downloaded.
    @ObservationIgnored private var currentWalk: [WalkPoint] = []

    private struct WalkPoint {
        let coordinate: Coordinate
        let time: Date
        let mode: TravelMode
    }

    init() {
        streets = Array(streetStore.streets.values)
        matcher = StreetMatcher(streets: streetStore.streets.values, walkedCells: progressStore.walkedCells)
        migrateLegacyProgress()
        // Streets completed before dates were saved get today's date.
        try? saveCompletedStreets()
        walkedLines = matcher.walkedLines()
        tracker.onLocations = { [weak self] locations in
            MainActor.assumeIsolated {
                self?.handle(locations)
            }
        }
    }

    // MARK: - Walks

    func toggleWalk() {
        if tracker.isTracking {
            tracker.stopTracking()
            currentWalk = []
            currentMode = nil
            cancelRetry()
        } else {
            currentWalk = []
            matcher.resetTrack()
            motion.requestPermission()
            tracker.startTracking()
        }
    }

    func counts(_ mode: TravelMode) -> Bool {
        switch mode {
        case .walking: true
        case .cycling: countsCycling
        case .driving: countsDriving
        }
    }

    private func handle(_ locations: [CLLocation]) {
        guard tracker.isTracking, !locations.isEmpty else { return }
        pendingLocations += locations
        Task { await processPendingLocations() }
    }

    /// Works out the travel mode of each new fix from the motion history,
    /// then matches the fixes whose mode counts. Runs one batch at a time.
    private func processPendingLocations() async {
        guard !isProcessingLocations else { return }
        isProcessingLocations = true
        defer { isProcessingLocations = false }

        while let first = pendingLocations.first, let last = pendingLocations.last {
            let batch = pendingLocations
            pendingLocations = []
            // Look back a few minutes: the activity in effect at the first
            // fix may have started well before it.
            let activities = await motion.activities(from: first.timestamp.addingTimeInterval(-300),
                                                     to: max(Date(), last.timestamp))
            var walked = Set<Int>()
            for location in batch {
                let mode = TravelMode.classify(
                    speed: location.speed,
                    activity: TravelMode.activity(at: location.timestamp, in: activities)
                )
                let point = WalkPoint(coordinate: Coordinate(location.coordinate),
                                      time: location.timestamp, mode: mode)
                currentWalk.append(point)
                walked.formUnion(match(point))
                currentMode = mode
            }
            record(walked)
            downloadStreetsIfNeeded(around: Coordinate(last.coordinate))
        }
    }

    private func match(_ point: WalkPoint) -> Set<Int> {
        guard counts(point.mode) else {
            // Do not join the next counted fix to one before this stretch.
            matcher.resetTrack()
            return []
        }
        return matcher.match(point.coordinate, at: point.time)
    }

    /// Saves newly walked chunks and refreshes the walked lines.
    private func record(_ walked: Set<Int>) {
        let new = walked.subtracting(matcher.walkedChunks)
        guard !new.isEmpty else { return }
        let cells = matcher.markWalked(new)
        walkedLines = matcher.walkedLines()
        walkedVersion += 1
        do {
            try progressStore.add(cells)
            try saveCompletedStreets()
        } catch {
            errorMessage = "Could not save your progress: \(error.localizedDescription)"
        }
    }

    /// Matches the current walk again, e.g. after new streets arrived.
    private func rematchCurrentWalk() {
        matcher.resetTrack()
        var walked = Set<Int>()
        for point in currentWalk {
            walked.formUnion(match(point))
        }
        record(walked)
    }

    // MARK: - Progress

    func progressSummary() -> ProgressSummary {
        ProgressSummary(streets: streetStore.streets, matcher: matcher,
                        completedAt: progressStore.completedStreets)
    }

    /// Remembers when streets were completed, for sorting the list.
    private func saveCompletedStreets() throws {
        let completed = ProgressSummary(streets: streetStore.streets, matcher: matcher).streets
            .filter(\.isCompleted)
            .map(\.name)
        try progressStore.markCompleted(completed)
    }

    /// Converts progress saved by version 0.1, which referred to
    /// OpenStreetMap way ids, into walked grid cells.
    private func migrateLegacyProgress() {
        let legacy = progressStore.legacyChunkIDs
        guard !legacy.isEmpty else { return }
        var walked = Set<Int>()
        for id in legacy {
            let parts = id.split(separator: ":")
            guard parts.count == 2, let streetID = Int64(parts[0]), let index = Int(parts[1]),
                  let indices = matcher.chunkIndicesByStreet[streetID], indices.indices.contains(index)
            else { continue }
            walked.insert(indices[index])
        }
        let cells = matcher.markWalked(walked)
        try? progressStore.finishMigration(with: cells)
    }

    /// Forgets all walked streets but keeps the downloaded streets.
    func deleteProgress() {
        do {
            try progressStore.deleteAll()
        } catch {
            errorMessage = "Could not delete your progress: \(error.localizedDescription)"
        }
        currentWalk = []
        matcher.resetTrack()
        matcher.rebuild(streets: streetStore.streets.values, walkedCells: [])
        walkedLines = []
        walkedVersion += 1
    }

    /// Removes everything the app has stored on this device.
    func deleteAllData() {
        deleteProgress()
        do {
            try streetStore.deleteAll()
        } catch {
            errorMessage = "Could not delete downloaded streets: \(error.localizedDescription)"
        }
        matcher.rebuild(streets: [], walkedCells: [])
        streets = []
        streetsVersion += 1
    }

    // MARK: - Streets

    /// Downloads the streets around the user if they are not on the device yet.
    func downloadStreetsIfNeeded(around coordinate: Coordinate) {
        guard !isDownloading, retryTask == nil,
              !streetStore.missingTiles(around: coordinate, margin: Self.downloadMargin).isEmpty
        else { return }
        Task { await downloadStreets(around: coordinate) }
    }

    func downloadStreets(around coordinate: Coordinate) async {
        guard !isDownloading else { return }
        isDownloading = true
        defer { isDownloading = false }

        do {
            for tile in streetStore.missingTiles(around: coordinate, margin: Self.downloadMargin) {
                let downloaded = try await tileClient.fetchStreets(in: tile)
                try streetStore.add(downloaded, fromTile: tile)
            }
            streets = Array(streetStore.streets.values)
            streetsVersion += 1
            matcher.rebuild(streets: streetStore.streets.values, walkedCells: progressStore.walkedCells)
            walkedLines = matcher.walkedLines()
            walkedVersion += 1
            rematchCurrentWalk()
            failedDownloads = 0
            isWaitingForStreetServer = false
        } catch {
            // No alert: the walk keeps being recorded in memory and is
            // matched as soon as a later attempt succeeds.
            failedDownloads += 1
            isWaitingForStreetServer = true
            scheduleRetry()
        }
    }

    private func scheduleRetry() {
        let delay = Self.retryDelay(afterFailures: failedDownloads)
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            self.isWaitingForStreetServer = false
            guard self.tracker.isTracking, let location = self.tracker.lastLocation else { return }
            self.downloadStreetsIfNeeded(around: Coordinate(location.coordinate))
        }
    }

    private func cancelRetry() {
        retryTask?.cancel()
        retryTask = nil
        failedDownloads = 0
        isWaitingForStreetServer = false
    }
}

extension Coordinate {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(lat: coordinate.latitude, lon: coordinate.longitude)
    }

    var clCoordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: lat, longitude: lon)
    }
}
