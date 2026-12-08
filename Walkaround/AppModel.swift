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
    private(set) var isDownloading = false
    var errorMessage: String?

    @ObservationIgnored private let streetStore = StreetStore()
    @ObservationIgnored private let overpass = OverpassClient()
    @ObservationIgnored private var lastFailedDownload: Date?

    init() {
        streets = Array(streetStore.streets.values)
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
        } else {
            tracker.startTracking()
        }
    }

    private func handle(_ locations: [CLLocation]) {
        guard let newest = locations.last else { return }
        downloadStreetsIfNeeded(around: Coordinate(newest.coordinate))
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
