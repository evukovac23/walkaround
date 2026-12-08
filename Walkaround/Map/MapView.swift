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

    @Environment(\.colorScheme) private var colorScheme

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
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var lastRecenterRequest = 0
        private var hasCenteredOnUser = false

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

            addSightLayers(to: style, isDark: isDark)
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
