import MapLibre
import SwiftUI

/// Open map tiles: OpenFreeMap serves OpenStreetMap data with no API key,
/// no account and no tracking cookies.
enum MapStyle {
    static let light = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
    static let dark = URL(string: "https://tiles.openfreemap.org/styles/dark")!

    static func url(for colorScheme: ColorScheme) -> URL {
        colorScheme == .dark ? dark : light
    }

    /// The dark style is almost black. These lift it to a softer dark
    /// gray, closer to Apple Maps, keeping roads and buildings readable.
    private static let darkOverrides: [String: UIColor] = [
        "background": UIColor(white: 0.17, alpha: 1),
        "landcover_ice_shelf": UIColor(white: 0.17, alpha: 1),
        "landuse_residential": UIColor(white: 0.19, alpha: 1),
        "landcover_wood": UIColor(red: 0.18, green: 0.23, blue: 0.19, alpha: 1),
        "landuse_park": UIColor(red: 0.18, green: 0.23, blue: 0.19, alpha: 1),
        "water": UIColor(red: 0.13, green: 0.18, blue: 0.24, alpha: 1),
        "waterway": UIColor(red: 0.13, green: 0.18, blue: 0.24, alpha: 1),
        "building": UIColor(white: 0.24, alpha: 1),
        "road_area_pier": UIColor(white: 0.17, alpha: 1),
        "road_pier": UIColor(white: 0.17, alpha: 1),
        "highway_path": UIColor(white: 0.30, alpha: 1),
        "highway_minor": UIColor(white: 0.31, alpha: 1),
        "highway_major_inner": UIColor(white: 0.34, alpha: 1),
        "highway_major_subtle": UIColor(white: 0.34, alpha: 1),
        "highway_motorway_subtle": UIColor(white: 0.34, alpha: 1),
        "railway": UIColor(white: 0.30, alpha: 1),
        "railway_minor": UIColor(white: 0.30, alpha: 1),
        "railway_transit": UIColor(white: 0.30, alpha: 1),
        "railway_dashline": UIColor(white: 0.17, alpha: 1),
        "railway_minor_dashline": UIColor(white: 0.17, alpha: 1),
        "railway_transit_dashline": UIColor(white: 0.17, alpha: 1),
    ]

    /// Applies `darkOverrides` to a freshly loaded dark style.
    static func brightenDarkStyle(_ style: MLNStyle) {
        for (identifier, color) in darkOverrides {
            let value = NSExpression(forConstantValue: color)
            switch style.layer(withIdentifier: identifier) {
            case let layer as MLNBackgroundStyleLayer: layer.backgroundColor = value
            case let layer as MLNFillStyleLayer: layer.fillColor = value
            case let layer as MLNLineStyleLayer: layer.lineColor = value
            default: break
            }
        }
    }
}

/// SwiftUI wrapper around MapLibre's MLNMapView that draws the
/// downloaded streets in grey and the walked parts in the accent color.
struct MapView: UIViewRepresentable {
    var streets: [Street]
    var streetsVersion: Int
    var walkedLines: [[Coordinate]]
    var walkedVersion: Int
    var sights: [Sight]
    var visitedSightIDs: Set<String>
    var sightsVersion: Int
    /// Incremented by the parent to re-center the map on the user.
    var recenterRequest: Int
    /// While true, one finger draws over streets and two fingers move the map.
    var isDrawing = false
    /// Streets drawn over, waiting to be saved.
    var drawnLines: [[Coordinate]] = []
    var drawnVersion = 0
    /// Called with each finished line and how far from it, in meters, a
    /// street may run at the current zoom.
    var onDraw: ([Coordinate], Double) -> Void = { _, _ in }

    @Environment(\.colorScheme) private var colorScheme

    /// Zoom level drawing switches to, so a finger is precise enough.
    static let drawingZoom = 16.5
    /// How far from the drawn line a street may run, in screen points.
    static let drawingTolerancePoints = 14.0

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero, styleURL: MapStyle.url(for: colorScheme))
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .follow
        mapView.zoomLevel = 15
        mapView.compassViewPosition = .topRight
        // Keep the MapLibre logo and the attribution button above the walk buttons.
        mapView.logoViewMargins = CGPoint(x: 16, y: 84)
        mapView.attributionButtonMargins = CGPoint(x: 16, y: 84)
        context.coordinator.lastRecenterRequest = recenterRequest

        let draw = UIPanGestureRecognizer(target: context.coordinator,
                                          action: #selector(Coordinator.handleDraw(_:)))
        draw.maximumNumberOfTouches = 1
        draw.isEnabled = false
        mapView.addGestureRecognizer(draw)
        context.coordinator.drawGesture = draw
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        let coordinator = context.coordinator
        let styleURL = MapStyle.url(for: colorScheme)
        if mapView.styleURL != styleURL {
            // The new style starts empty; didFinishLoading adds the street layers again.
            mapView.styleURL = styleURL
        }
        if recenterRequest != coordinator.lastRecenterRequest {
            coordinator.lastRecenterRequest = recenterRequest
            mapView.setUserTrackingMode(.follow, animated: true, completionHandler: nil)
        }
        coordinator.setStreets(streets, version: streetsVersion)
        coordinator.setWalkedLines(walkedLines, version: walkedVersion)
        coordinator.setSights(sights, visited: visitedSightIDs, version: sightsVersion)
        coordinator.setDrawnLines(drawnLines, version: drawnVersion)
        coordinator.onDraw = onDraw
        coordinator.setDrawing(isDrawing, in: mapView)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var lastRecenterRequest = 0
        private var hasCenteredOnUser = false

        var drawGesture: UIPanGestureRecognizer?
        var onDraw: ([Coordinate], Double) -> Void = { _, _ in }
        private var isDrawing = false
        /// The map's own one-finger pans, made to need two fingers while drawing.
        private var mapPans: [UIPanGestureRecognizer] = []
        private var stroke: [CLLocationCoordinate2D] = []
        private var lastStrokePoint: CGPoint?
        private var strokeSource: MLNShapeSource?
        private var drawnLines: [[Coordinate]] = []
        private var drawnVersion = -1
        private var drawnSource: MLNShapeSource?

        func setDrawnLines(_ lines: [[Coordinate]], version: Int) {
            guard version != drawnVersion else { return }
            drawnLines = lines
            drawnVersion = version
            drawnSource?.shape = MapShapes.polylines(lines)
        }

        func setDrawing(_ drawing: Bool, in mapView: MLNMapView) {
            guard drawing != isDrawing else { return }
            isDrawing = drawing
            drawGesture?.isEnabled = drawing
            if drawing {
                mapPans = (mapView.gestureRecognizers ?? []).compactMap { $0 as? UIPanGestureRecognizer }
                    .filter { $0 !== drawGesture && $0.minimumNumberOfTouches == 1 }
                mapPans.forEach { $0.minimumNumberOfTouches = 2 }
                // Following the user would move the map away under the finger.
                mapView.userTrackingMode = .none
                if mapView.zoomLevel < MapView.drawingZoom - 0.5 {
                    mapView.setZoomLevel(MapView.drawingZoom, animated: true)
                }
            } else {
                mapPans.forEach { $0.minimumNumberOfTouches = 1 }
                mapPans = []
                stroke = []
                strokeSource?.shape = MapShapes.polylines([])
            }
        }

        @objc func handleDraw(_ gesture: UIPanGestureRecognizer) {
            guard let mapView = gesture.view as? MLNMapView else { return }
            let point = gesture.location(in: mapView)
            switch gesture.state {
            case .began:
                // The pan starts after the finger moved a little; start where it touched down.
                let start = CGPoint(x: point.x - gesture.translation(in: mapView).x,
                                    y: point.y - gesture.translation(in: mapView).y)
                stroke = [mapView.convert(start, toCoordinateFrom: mapView),
                          mapView.convert(point, toCoordinateFrom: mapView)]
                lastStrokePoint = point
            case .changed:
                if let last = lastStrokePoint, hypot(point.x - last.x, point.y - last.y) < 3 { return }
                stroke.append(mapView.convert(point, toCoordinateFrom: mapView))
                lastStrokePoint = point
            case .ended:
                let path = stroke.map { Coordinate(lat: $0.latitude, lon: $0.longitude) }
                let metersPerPoint = mapView.metersPerPoint(atLatitude: mapView.centerCoordinate.latitude)
                onDraw(path, MapView.drawingTolerancePoints * metersPerPoint)
                stroke = []
            default:
                stroke = []
            }
            strokeSource?.shape = MapShapes.polylines(
                [stroke.map { Coordinate(lat: $0.latitude, lon: $0.longitude) }])
        }

        private var streets: [Street] = []
        private var streetsVersion = -1
        private var streetsSource: MLNShapeSource?

        private var walkedLines: [[Coordinate]] = []
        private var walkedVersion = -1
        private var walkedSource: MLNShapeSource?

        private var sights: [Sight] = []
        private var visitedSightIDs: Set<String> = []
        private var sightsVersion = -1
        private var sightsSource: MLNShapeSource?

        func setStreets(_ streets: [Street], version: Int) {
            guard version != streetsVersion else { return }
            self.streets = streets
            streetsVersion = version
            streetsSource?.shape = MapShapes.polylines(streets.map(\.points))
        }

        func setWalkedLines(_ lines: [[Coordinate]], version: Int) {
            guard version != walkedVersion else { return }
            walkedLines = lines
            walkedVersion = version
            walkedSource?.shape = MapShapes.polylines(lines)
        }

        func setSights(_ sights: [Sight], visited: Set<String>, version: Int) {
            guard version != sightsVersion else { return }
            self.sights = sights
            visitedSightIDs = visited
            sightsVersion = version
            sightsSource?.shape = MapShapes.points(sights, visited: visited)
        }

        /// Follow mode set before the first fix can be dropped, leaving the
        /// map at 0,0. Center once when the first position arrives.
        func mapView(_ mapView: MLNMapView, didUpdate userLocation: MLNUserLocation?) {
            guard !hasCenteredOnUser, let coordinate = userLocation?.location?.coordinate,
                  CLLocationCoordinate2DIsValid(coordinate)
            else { return }
            hasCenteredOnUser = true
            mapView.setCenter(coordinate, zoomLevel: 15, animated: false)
            mapView.userTrackingMode = .follow
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            let source = MLNShapeSource(identifier: "walkaround-streets",
                                        shape: MapShapes.polylines(streets.map(\.points)),
                                        options: nil)
            style.addSource(source)
            streetsSource = source

            let layer = MLNLineStyleLayer(identifier: "walkaround-streets", source: source)
            let isDark = mapView.styleURL == MapStyle.dark
            if isDark {
                MapStyle.brightenDarkStyle(style)
            }
            layer.lineColor = NSExpression(forConstantValue: UIColor.systemGray)
            layer.lineOpacity = NSExpression(forConstantValue: isDark ? 0.6 : 0.45)
            layer.lineWidth = MapShapes.widthByZoom(scale: 1)
            layer.lineCap = NSExpression(forConstantValue: "round")
            layer.lineJoin = NSExpression(forConstantValue: "round")
            MapShapes.insertBelowLabels(layer, in: style)

            let walked = MLNShapeSource(identifier: "walkaround-walked",
                                        shape: MapShapes.polylines(walkedLines),
                                        options: nil)
            style.addSource(walked)
            walkedSource = walked

            let walkedLayer = MLNLineStyleLayer(identifier: "walkaround-walked", source: walked)
            walkedLayer.lineColor = NSExpression(forConstantValue: UIColor(named: "AccentColor") ?? .systemGreen)
            walkedLayer.lineOpacity = NSExpression(forConstantValue: 0.9)
            walkedLayer.lineWidth = MapShapes.widthByZoom(scale: 1.4)
            walkedLayer.lineCap = NSExpression(forConstantValue: "round")
            walkedLayer.lineJoin = NSExpression(forConstantValue: "round")
            MapShapes.insertBelowLabels(walkedLayer, in: style)

            addDrawingLayers(to: style)
            addSightLayers(to: style, isDark: isDark)
        }

        /// Streets drawn over in blue until saved, and the finger's line.
        private func addDrawingLayers(to style: MLNStyle) {
            let drawn = MLNShapeSource(identifier: "walkaround-drawn",
                                       shape: MapShapes.polylines(drawnLines), options: nil)
            style.addSource(drawn)
            drawnSource = drawn
            let drawnLayer = MLNLineStyleLayer(identifier: "walkaround-drawn", source: drawn)
            drawnLayer.lineColor = NSExpression(forConstantValue: UIColor.systemBlue)
            drawnLayer.lineOpacity = NSExpression(forConstantValue: 0.9)
            drawnLayer.lineWidth = MapShapes.widthByZoom(scale: 1.4)
            drawnLayer.lineCap = NSExpression(forConstantValue: "round")
            drawnLayer.lineJoin = NSExpression(forConstantValue: "round")
            MapShapes.insertBelowLabels(drawnLayer, in: style)

            let stroke = MLNShapeSource(identifier: "walkaround-stroke",
                                        shape: MapShapes.polylines([]), options: nil)
            style.addSource(stroke)
            strokeSource = stroke
            let strokeLayer = MLNLineStyleLayer(identifier: "walkaround-stroke", source: stroke)
            strokeLayer.lineColor = NSExpression(forConstantValue: UIColor.systemBlue)
            strokeLayer.lineOpacity = NSExpression(forConstantValue: 0.35)
            strokeLayer.lineWidth = NSExpression(forConstantValue: MapView.drawingTolerancePoints * 2)
            strokeLayer.lineCap = NSExpression(forConstantValue: "round")
            strokeLayer.lineJoin = NSExpression(forConstantValue: "round")
            style.addLayer(strokeLayer)
        }

        /// Sights as orange dots, green once visited, named when zoomed in.
        private func addSightLayers(to style: MLNStyle, isDark: Bool) {
            let source = MLNShapeSource(identifier: "walkaround-sights",
                                        shape: MapShapes.points(sights, visited: visitedSightIDs),
                                        options: nil)
            style.addSource(source)
            sightsSource = source

            let accent = UIColor(named: "AccentColor") ?? .systemGreen
            let color = NSExpression(
                forConditional: NSPredicate(format: "visited == YES"),
                trueExpression: NSExpression(forConstantValue: accent),
                falseExpression: NSExpression(forConstantValue: UIColor.systemOrange))

            let dots = MLNCircleStyleLayer(identifier: "walkaround-sights", source: source)
            dots.circleColor = color
            dots.circleRadius = NSExpression(
                forMLNInterpolating: .zoomLevelVariable, curveType: .linear, parameters: nil,
                stops: NSExpression(forConstantValue: [12: 3, 15: 6, 18: 9]))
            dots.circleStrokeColor = NSExpression(forConstantValue: UIColor.white)
            dots.circleStrokeWidth = NSExpression(forConstantValue: 2)
            dots.minimumZoomLevel = 13
            style.addLayer(dots)

            let names = MLNSymbolStyleLayer(identifier: "walkaround-sight-names", source: source)
            names.text = NSExpression(forKeyPath: "name")
            names.textFontNames = NSExpression(forConstantValue: ["Noto Sans Regular"])
            names.textFontSize = NSExpression(forConstantValue: 12)
            names.textColor = color
            names.textHaloColor = NSExpression(forConstantValue: isDark ? UIColor.black : UIColor.white)
            names.textHaloWidth = NSExpression(forConstantValue: 1.5)
            names.textAnchor = NSExpression(forConstantValue: "top")
            names.textOffset = NSExpression(forConstantValue: NSValue(cgVector: CGVector(dx: 0, dy: 0.9)))
            names.maximumTextWidth = NSExpression(forConstantValue: 8)
            names.symbolSortKey = NSExpression(forKeyPath: "importance")
            names.minimumZoomLevel = 16
            style.addLayer(names)
        }
    }
}

/// Helpers for building MapLibre shapes and layers.
enum MapShapes {
    static func polylines(_ lines: [[Coordinate]]) -> MLNShapeCollectionFeature {
        let features = lines.filter { $0.count >= 2 }.map { points -> MLNPolylineFeature in
            var coordinates = points.map(\.clCoordinate)
            return MLNPolylineFeature(coordinates: &coordinates, count: UInt(coordinates.count))
        }
        return MLNShapeCollectionFeature(shapes: features)
    }

    /// Line width that grows with zoom so streets stay readable.
    static func points(_ sights: [Sight], visited: Set<String>) -> MLNShapeCollectionFeature {
        let features = sights.map { sight -> MLNPointFeature in
            let feature = MLNPointFeature()
            feature.coordinate = sight.coordinate.clCoordinate
            feature.attributes = ["name": sight.name, "visited": visited.contains(sight.id),
                                  "importance": sight.importance]
            return feature
        }
        return MLNShapeCollectionFeature(shapes: features)
    }

    static func widthByZoom(scale: Double) -> NSExpression {
        let stops: [NSNumber: NSNumber] = [
            12: NSNumber(value: 1.5 * scale),
            15: NSNumber(value: 4 * scale),
            18: NSNumber(value: 12 * scale),
        ]
        // Built with MapLibre's API: iOS forbids custom functions in NSExpression format strings.
        return NSExpression(forMLNInterpolating: .zoomLevelVariable,
                            curveType: .linear,
                            parameters: nil,
                            stops: NSExpression(forConstantValue: stops))
    }

    /// Adds `layer` above all roads and buildings but under the labels,
    /// so street names stay on top. Styles mix the order of label layers
    /// differently, so this goes above the last layer that is not a label.
    static func insertBelowLabels(_ layer: MLNStyleLayer, in style: MLNStyle) {
        if let lastShape = style.layers.last(where: { !($0 is MLNSymbolStyleLayer) }) {
            style.insertLayer(layer, above: lastShape)
        } else {
            style.addLayer(layer)
        }
    }
}
