import MapLibre
import SwiftUI

/// Open map tiles: OpenFreeMap serves OpenStreetMap data with no API key,
/// no account and no tracking cookies.
enum MapStyle {
    static let url = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
}

/// SwiftUI wrapper around MapLibre's MLNMapView that draws the
/// downloaded streets on top of the base map.
struct MapView: UIViewRepresentable {
    var streets: [Street]
    var streetsVersion: Int
    /// Incremented by the parent to re-center the map on the user.
    var recenterRequest: Int

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MLNMapView {
        let mapView = MLNMapView(frame: .zero, styleURL: MapStyle.url)
        mapView.delegate = context.coordinator
        mapView.showsUserLocation = true
        mapView.userTrackingMode = .follow
        mapView.zoomLevel = 15
        mapView.compassViewPosition = .topLeft
        context.coordinator.lastRecenterRequest = recenterRequest
        return mapView
    }

    func updateUIView(_ mapView: MLNMapView, context: Context) {
        let coordinator = context.coordinator
        if recenterRequest != coordinator.lastRecenterRequest {
            coordinator.lastRecenterRequest = recenterRequest
            mapView.setUserTrackingMode(.follow, animated: true, completionHandler: nil)
        }
        coordinator.setStreets(streets, version: streetsVersion)
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var lastRecenterRequest = 0

        private var streets: [Street] = []
        private var streetsVersion = -1
        private var streetsSource: MLNShapeSource?

        func setStreets(_ streets: [Street], version: Int) {
            guard version != streetsVersion else { return }
            self.streets = streets
            streetsVersion = version
            streetsSource?.shape = MapShapes.polylines(streets.map(\.points))
        }

        func mapView(_ mapView: MLNMapView, didFinishLoading style: MLNStyle) {
            let source = MLNShapeSource(identifier: "walkaround-streets",
                                        shape: MapShapes.polylines(streets.map(\.points)),
                                        options: nil)
            style.addSource(source)
            streetsSource = source

            let layer = MLNLineStyleLayer(identifier: "walkaround-streets", source: source)
            layer.lineColor = NSExpression(forConstantValue: UIColor.systemGray)
            layer.lineOpacity = NSExpression(forConstantValue: 0.45)
            layer.lineWidth = MapShapes.widthByZoom(scale: 1)
            layer.lineCap = NSExpression(forConstantValue: "round")
            layer.lineJoin = NSExpression(forConstantValue: "round")
            MapShapes.insertBelowLabels(layer, in: style)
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
    static func widthByZoom(scale: Double) -> NSExpression {
        let stops: [NSNumber: NSNumber] = [
            12: NSNumber(value: 1.5 * scale),
            15: NSNumber(value: 4 * scale),
            18: NSNumber(value: 12 * scale),
        ]
        return NSExpression(
            format: "mgl_interpolate:withCurveType:parameters:stops:($zoomLevel, 'linear', nil, %@)",
            stops
        )
    }

    /// Adds `layer` under the first label layer, so street names stay on top.
    static func insertBelowLabels(_ layer: MLNStyleLayer, in style: MLNStyle) {
        if let firstLabels = style.layers.first(where: { $0 is MLNSymbolStyleLayer }) {
            style.insertLayer(layer, below: firstLabels)
        } else {
            style.addLayer(layer)
        }
    }
}
