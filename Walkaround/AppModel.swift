import CoreLocation
import Foundation
import Observation

/// Ties together location tracking, street downloads and local storage.
@MainActor
@Observable
final class AppModel {
    /// Streets are downloaded for a square this many meters from the user.
    static let downloadRadius: Double = 1500
    /// A new download starts when the user gets this close to the edge.
    static let downloadMargin: Double = 400
    /// Wait this long before retrying a failed download.
    static let retryDelay: TimeInterval = 60

    let tracker = LocationTracker()

    private(set) var streets: [Street] = []
    /// Changes whenever `streets` changes, so the map redraws only then.
    private(set) var streetsVersion = 0
    /// Walked parts of streets, as lines to draw.
    private(set) var walkedLines: [[Coordinate]] = []
    /// Changes whenever `walkedLines` changes.
    private(set) var walkedVersion = 0
    private(set) var isDownloading = false
    var errorMessage: String?

    @ObservationIgnored private let streetStore = StreetStore()
    @ObservationIgnored private let progressStore = ProgressStore()
    @ObservationIgnored private let matcher: StreetMatcher
    @ObservationIgnored private let overpass = OverpassClient()
    @ObservationIgnored private var lastFailedDownload: Date?
    /// Positions of the current walk, kept in memory only so they can be
    /// matched again once the streets around them have been downloaded.
    @ObservationIgnored private var currentWalk: [(coordinate: Coordinate, time: Date)] = []

    init() {
        streets = Array(streetStore.streets.values)
        matcher = StreetMatcher(streets: streetStore.streets.values)
        walkedLines = matcher.walkedLines(progressStore.walkedChunks)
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
        } else {
            currentWalk = []
            matcher.resetTrack()
            tracker.startTracking()
        }
    }

    private func handle(_ locations: [CLLocation]) {
        guard tracker.isTracking, let newest = locations.last else { return }
        var walked = Set<String>()
        for location in locations {
            let coordinate = Coordinate(location.coordinate)
            currentWalk.append((coordinate, location.timestamp))
            walked.formUnion(matcher.match(coordinate, at: location.timestamp))
        }
        record(walked)
        downloadStreetsIfNeeded(around: Coordinate(newest.coordinate))
    }

    /// Saves newly walked chunks and refreshes the walked lines.
    private func record(_ walked: Set<String>) {
        guard !walked.isEmpty else { return }
        do {
            let new = try progressStore.add(walked)
            guard !new.isEmpty else { return }
            walkedLines = matcher.walkedLines(progressStore.walkedChunks)
            walkedVersion += 1
        } catch {
            errorMessage = "Could not save your progress: \(error.localizedDescription)"
        }
    }

    /// Matches the current walk again, e.g. after new streets arrived.
    private func rematchCurrentWalk() {
        matcher.resetTrack()
        var walked = Set<String>()
        for point in currentWalk {
            walked.formUnion(matcher.match(point.coordinate, at: point.time))
        }
        record(walked)
    }

    // MARK: - Progress

    func progressSummary() -> ProgressSummary {
        ProgressSummary(streets: streetStore.streets,
                        chunksByStreet: matcher.chunksByStreet,
                        walked: progressStore.walkedChunks)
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
        matcher.rebuild(streets: [])
        streets = []
        streetsVersion += 1
    }

    // MARK: - Streets

    /// Downloads the streets around the user if they are not on the device yet.
    func downloadStreetsIfNeeded(around coordinate: Coordinate) {
        guard !isDownloading,
              !streetStore.covers(coordinate, margin: Self.downloadMargin)
        else { return }
        if let lastFailedDownload, Date().timeIntervalSince(lastFailedDownload) < Self.retryDelay {
            return
        }
        Task { await downloadStreets(around: coordinate) }
    }

    func downloadStreets(around coordinate: Coordinate) async {
        guard !isDownloading else { return }
        isDownloading = true
        defer { isDownloading = false }

        let area = BoundingBox.around(coordinate, radius: Self.downloadRadius)
        do {
            let downloaded = try await overpass.fetchStreets(in: area)
            try streetStore.add(downloaded, downloadedFor: area)
            streets = Array(streetStore.streets.values)
            streetsVersion += 1
            matcher.rebuild(streets: streetStore.streets.values)
            // Chunk ids are stable, so lines also refresh for re-downloaded streets.
            walkedLines = matcher.walkedLines(progressStore.walkedChunks)
            walkedVersion += 1
            rematchCurrentWalk()
            lastFailedDownload = nil
        } catch {
            lastFailedDownload = Date()
            errorMessage = "Could not download streets: \(error.localizedDescription)"
        }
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
