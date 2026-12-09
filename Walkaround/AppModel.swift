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
    /// At most this many tiles are downloaded in one go to fill in the
    /// neighbourhoods being walked; the rest follow next time.
    static let maxCoverageTiles = 80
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
    /// Neighbourhoods and cities just completed, waiting to be shown.
    private(set) var pendingAwards: [Award] = []
    /// Sights on the device, to draw and list.
    private(set) var sights: [Sight] = []
    /// Ids of the visited sights.
    private(set) var visitedSightIDs: Set<String> = []
    /// Changes whenever `sights` or `visitedSightIDs` change.
    private(set) var sightsVersion = 0
    /// A sight just visited, shown briefly over the map.
    private(set) var justVisited: Sight?
    var errorMessage: String?
    /// Streets drawn over on the map, waiting to be saved, as lines to draw.
    private(set) var drawnLines: [[Coordinate]] = []
    /// Changes whenever `drawnLines` changes.
    private(set) var drawnVersion = 0
    /// Length in meters of the streets drawn over.
    private(set) var drawnLength = 0.0
    /// Whether there is a drawn line to undo.
    var hasDrawnLines: Bool { !drawnPaths.isEmpty }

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
    @ObservationIgnored private var neighbourhoodMap = NeighbourhoodMap()
    @ObservationIgnored private let tileClient = StreetTileClient()
    @ObservationIgnored private let motion = MotionActivityDetector()
    /// Fixes waiting for their travel mode to be worked out.
    @ObservationIgnored private var pendingLocations: [CLLocation] = []
    @ObservationIgnored private var isProcessingLocations = false
    @ObservationIgnored private var failedDownloads = 0
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var hideVisitTask: Task<Void, Never>?
    /// Positions of the current walk, kept in memory only so they can be
    /// matched again once the streets around them have been downloaded.
    @ObservationIgnored private var currentWalk: [WalkPoint] = []
    /// Lines drawn on the map, with the tolerance each was drawn at.
    @ObservationIgnored private var drawnPaths: [(path: [Coordinate], tolerance: Double)] = []
    @ObservationIgnored private var drawnChunks: Set<Int> = []

    private struct WalkPoint {
        let coordinate: Coordinate
        let time: Date
        let mode: TravelMode
        /// Horizontal accuracy in meters.
        let accuracy: Double
        /// Satellite fixes come with a speed; Wi-Fi and cell positions,
        /// which are what the phone uses indoors, have none.
        let isFromSatellites: Bool

        /// Precise enough to mark streets as walked in this travel mode.
        var isPrecise: Bool {
            isFromSatellites && accuracy >= 0 && accuracy <= mode.maxMatchingAccuracy
        }
    }

    init() {
        streets = Array(streetStore.streets.values)
        matcher = StreetMatcher(streets: streetStore.streets.values, walkedCells: progressStore.walkedCells)
        migrateLegacyProgress()
        // Streets completed before dates were saved get today's date.
        try? saveCompletedStreets()
        walkedLines = matcher.walkedLines()
        sights = streetStore.sights
        visitedSightIDs = Set(progressStore.visitedSights.keys)
        rebuildNeighbourhoods()
        checkAwards()
        Task { await completeNeighbourhoodCoverage() }
        tracker.onLocations = { [weak self] locations in
            MainActor.assumeIsolated {
                self?.handle(locations)
            }
        }
        tracker.onTrackingChange = { [weak self] in
            MainActor.assumeIsolated {
                self?.publishWidgetState()
            }
        }
        // A walk does not outlive the app, whatever the widgets last showed.
        publishWidgetState()
    }

    /// The one model of the app. Widgets and controls start walks through
    /// it even when the app was launched in the background, with no window.
    static let shared = AppModel()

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
        publishWidgetState()
    }

    /// Starts or stops a walk, e.g. from a widget or control.
    func setWalking(_ walking: Bool) {
        if walking != tracker.isTracking {
            toggleWalk()
        } else {
            publishWidgetState()
        }
    }

    /// Tells the widgets whether a walk is on and how far the user has walked.
    func publishWidgetState() {
        WidgetState.isWalking = tracker.isTracking
        let summary = progressSummary()
        WidgetState.walkedMeters = summary.walkedLength
        WidgetState.completedStreets = summary.completedCount
        WidgetState.reload()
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
                                      time: location.timestamp, mode: mode,
                                      accuracy: location.horizontalAccuracy,
                                      isFromSatellites: location.speed >= 0)
                currentWalk.append(point)
                walked.formUnion(match(point))
                if counts(point.mode), point.isPrecise {
                    visitSights(near: point.coordinate)
                }
                currentMode = mode
            }
            record(walked)
            downloadStreetsIfNeeded(around: Coordinate(last.coordinate))
        }
    }

    private func match(_ point: WalkPoint) -> Set<Int> {
        guard counts(point.mode), point.isPrecise else {
            // Do not join the next counted fix to one before this stretch.
            matcher.resetTrack()
            return []
        }
        return matcher.match(point.coordinate, at: point.time,
                             maxSpeed: point.mode.maxPlausibleSpeed,
                             maxGapDistance: point.mode.maxGapDistance)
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
        checkAwards()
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

    /// Sights with their visit dates, nearest unvisited first when the
    /// position is known, visited ones last.
    func sightList() -> [SightProgress] {
        let here = tracker.lastLocation.map { Coordinate($0.coordinate) }
        return sights
            .map { sight in
                SightProgress(sight: sight, visitedAt: progressStore.visitedSights[sight.id],
                              distance: here.map { Geo.distance($0, sight.coordinate) })
            }
            .sorted(by: SightProgress.isOrderedBefore)
    }

    /// Marks sights within visiting distance as visited.
    private func visitSights(near coordinate: Coordinate) {
        for sight in sights
        where !visitedSightIDs.contains(sight.id)
            && Geo.distance(coordinate, sight.coordinate) <= Sight.visitDistance {
            do {
                try progressStore.markVisited(sight.id)
            } catch {
                errorMessage = "Could not save your progress: \(error.localizedDescription)"
                return
            }
            visitedSightIDs.insert(sight.id)
            sightsVersion += 1
            showVisit(sight)
        }
    }

    private func showVisit(_ sight: Sight) {
        justVisited = sight
        hideVisitTask?.cancel()
        hideVisitTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self?.justVisited = nil
        }
    }

    func neighbourhoodSummary() -> NeighbourhoodSummary {
        NeighbourhoodSummary(map: neighbourhoodMap, streets: streetStore.streets, matcher: matcher,
                             downloadedTiles: streetStore.tiles,
                             completedAt: progressStore.completedNeighbourhoods)
    }

    /// Completed neighbourhoods and cities, most recent first.
    func awards() -> [Award] {
        let summary = neighbourhoodSummary()
        let neighbourhoods = summary.neighbourhoods.filter(\.isCompleted).map(Award.init)
        let cities = summary.cities.filter(\.isCompleted).map(Award.init)
        return (cities + neighbourhoods).sorted { $0.date > $1.date }
    }

    /// Hides the award on screen and shows the next one, if any.
    func dismissAward() {
        if !pendingAwards.isEmpty { pendingAwards.removeFirst() }
    }

    private func rebuildNeighbourhoods() {
        neighbourhoodMap = NeighbourhoodMap(places: streetStore.places, streets: streetStore.streets.values)
    }

    /// Saves newly completed neighbourhoods and cities and queues their awards.
    private func checkAwards() {
        let summary = neighbourhoodSummary()
        var completed: [String: Award] = [:]
        for neighbourhood in summary.neighbourhoods where neighbourhood.isCompleted {
            completed[neighbourhood.id] = Award(neighbourhood)
        }
        for city in summary.cities where city.isCompleted {
            completed[NeighbourhoodSummary.cityKey(city.name)] = Award(city)
        }
        guard !completed.isEmpty else { return }
        do {
            let new = try progressStore.markNeighbourhoodsCompleted(completed.keys)
            // A completed city is shown after the neighbourhood that completed it.
            pendingAwards += new.compactMap { completed[$0] }
                .sorted { ($0.kind == .city ? 1 : 0) < ($1.kind == .city ? 1 : 0) }
        } catch {
            errorMessage = "Could not save your progress: \(error.localizedDescription)"
        }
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

    // MARK: - Drawing walked streets

    /// Adds a line drawn on the map over streets walked before the app was
    /// installed or while it was not recording. Nothing is saved until
    /// `saveDrawing()`.
    /// - Parameter tolerance: how far from the line, in meters, a street
    ///   may run, from how precise a finger is at the current zoom.
    func addDrawnLine(_ path: [Coordinate], tolerance: Double) {
        guard path.count >= 2 else { return }
        drawnPaths.append((path, tolerance))
        rematchDrawing()
    }

    func undoDrawnLine() {
        guard !drawnPaths.isEmpty else { return }
        drawnPaths.removeLast()
        rematchDrawing()
    }

    func discardDrawing() {
        drawnPaths = []
        rematchDrawing()
    }

    /// Saves the streets drawn over as walked.
    func saveDrawing() {
        let chunks = drawnChunks
        drawnPaths = []
        rematchDrawing()
        guard !chunks.isEmpty else { return }
        let cells = matcher.markWalked(chunks)
        do {
            try progressStore.add(cells)
            try saveCompletedStreets()
        } catch {
            errorMessage = "Could not save your progress: \(error.localizedDescription)"
        }
        walkedLines = matcher.walkedLines()
        walkedVersion += 1
        publishWidgetState()
        checkAwards()
    }

    /// Matches the drawn lines again, also after the streets or the walked
    /// chunks changed, since chunk indices change with them.
    private func rematchDrawing() {
        var chunks = Set<Int>()
        for (path, tolerance) in drawnPaths {
            chunks.formUnion(matcher.chunks(alongDrawn: path, tolerance: tolerance))
        }
        drawnChunks = chunks
        drawnLines = matcher.lines(for: chunks)
        drawnLength = chunks.reduce(0) { $0 + matcher.chunks[$1].length }
        drawnVersion += 1
    }

    /// Forgets the walked parts of every street with this name, e.g. after
    /// GPS drift filled it in. Crossing streets keep their progress.
    func resetStreet(named name: String) {
        let target = Set(streetStore.streets.values.filter { $0.name == name }.map(\.id))
        var cellsToRemove = Set<Int64>()
        var cellsToKeep = Set<Int64>()
        for (index, chunk) in matcher.chunks.enumerated() {
            if target.contains(chunk.streetID) {
                // A chunk counts as walked when its points are in or next
                // to a walked cell, so the neighbors go too.
                for point in WalkGrid.samples(from: chunk.start, to: chunk.end) {
                    cellsToRemove.formUnion(WalkGrid.neighborhood(WalkGrid.cell(point)))
                }
            } else if matcher.walkedChunks.contains(index) {
                cellsToKeep.formUnion(WalkGrid.cells(from: chunk.start, to: chunk.end))
            }
        }
        do {
            try progressStore.remove(cellsToRemove.subtracting(cellsToKeep), completedStreet: name)
        } catch {
            errorMessage = "Could not save your progress: \(error.localizedDescription)"
        }
        // The walk so far would fill the street in again when matched anew.
        currentWalk = []
        matcher.resetTrack()
        matcher.rebuild(streets: streetStore.streets.values, walkedCells: progressStore.walkedCells)
        rematchDrawing()
        walkedLines = matcher.walkedLines()
        walkedVersion += 1
        publishWidgetState()
    }

    /// The walked streets as a file to keep outside the app.
    func exportProgress() throws -> Data {
        try progressStore.exportData()
    }

    /// Adds the progress of an exported file to the current progress.
    func importProgress(_ data: Data) throws {
        try progressStore.merge(exported: data)
        currentWalk = []
        matcher.resetTrack()
        matcher.rebuild(streets: streetStore.streets.values, walkedCells: progressStore.walkedCells)
        rematchDrawing()
        walkedLines = matcher.walkedLines()
        walkedVersion += 1
        publishWidgetState()
        visitedSightIDs = Set(progressStore.visitedSights.keys)
        sightsVersion += 1
        // Awards already earned come with the file, so none pop up again.
        checkAwards()
    }

    /// Forgets all walked streets but keeps the downloaded streets.
    func deleteProgress() {
        do {
            try progressStore.deleteAll()
        } catch {
            errorMessage = "Could not delete your progress: \(error.localizedDescription)"
        }
        currentWalk = []
        pendingAwards = []
        visitedSightIDs = []
        sightsVersion += 1
        matcher.resetTrack()
        matcher.rebuild(streets: streetStore.streets.values, walkedCells: [])
        rematchDrawing()
        walkedLines = []
        walkedVersion += 1
        publishWidgetState()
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
        rematchDrawing()
        neighbourhoodMap = NeighbourhoodMap()
        sights = []
        sightsVersion += 1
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
        let tiles = streetStore.missingTiles(around: coordinate, margin: Self.downloadMargin)
        guard await download(tiles, retryOnFailure: true) else { return }
        await completeNeighbourhoodCoverage()
    }

    /// Downloads tiles one after another. Returns false if one failed.
    private func download(_ tiles: [TileKey], retryOnFailure: Bool) async -> Bool {
        guard !isDownloading, !tiles.isEmpty else { return false }
        isDownloading = true
        defer { isDownloading = false }

        var added = 0
        defer { if added > 0 { streetsChanged() } }
        do {
            for tile in tiles {
                try streetStore.add(try await tileClient.fetchTile(tile), fromTile: tile)
                added += 1
            }
            failedDownloads = 0
            isWaitingForStreetServer = false
            return true
        } catch {
            // No alert: the walk keeps being recorded in memory and is
            // matched as soon as a later attempt succeeds.
            if retryOnFailure {
                failedDownloads += 1
                isWaitingForStreetServer = true
                scheduleRetry()
            }
            return false
        }
    }

    private func streetsChanged() {
        streets = Array(streetStore.streets.values)
        streetsVersion += 1
        sights = streetStore.sights
        sightsVersion += 1
        matcher.rebuild(streets: streetStore.streets.values, walkedCells: progressStore.walkedCells)
        rematchDrawing()
        walkedLines = matcher.walkedLines()
        walkedVersion += 1
        rebuildNeighbourhoods()
        rematchCurrentWalk()
        checkAwards()
    }

    /// A neighbourhood is only completed once all of its streets are on the
    /// device, and a city once all of its neighbourhoods are. This downloads
    /// the tiles around the neighbourhoods being walked, and around the
    /// rest of their cities, until none of their streets is missing.
    private func completeNeighbourhoodCoverage() async {
        var downloaded = 0
        while downloaded < Self.maxCoverageTiles {
            let tiles = Array(tilesNeededForNeighbourhoods().prefix(Self.maxCoverageTiles - downloaded))
            guard !tiles.isEmpty, await download(tiles, retryOnFailure: false) else { return }
            downloaded += tiles.count
        }
    }

    private func tilesNeededForNeighbourhoods() -> [TileKey] {
        var started = Set<String>()
        for index in matcher.walkedChunks {
            if let id = neighbourhoodMap.neighbourhoodByStreet[matcher.chunks[index].streetID] {
                started.insert(id)
            }
        }
        var ids = started
        for city in Set(started.compactMap { neighbourhoodMap.neighbourhoods[$0]?.city }) {
            ids.formUnion(neighbourhoodMap.neighbourhoodIDs(inCity: city))
        }
        let missing = neighbourhoodMap.missingTiles(for: ids, downloaded: streetStore.tiles)
            .union(streetStore.tilesWithoutPlaces)
        return missing.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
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
