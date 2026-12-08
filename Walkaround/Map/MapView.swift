import MapLibre
import SwiftUI

/// Open map tiles: OpenFreeMap serves OpenStreetMap data with no API key,
/// no account and no tracking cookies.
enum MapStyle {
    static let url = URL(string: "https://tiles.openfreemap.org/styles/liberty")!
}

/// SwiftUI wrapper around MapLibre's MLNMapView.
struct MapView: UIViewRepresentable {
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
        if recenterRequest != context.coordinator.lastRecenterRequest {
            context.coordinator.lastRecenterRequest = recenterRequest
            mapView.setUserTrackingMode(.follow, animated: true, completionHandler: nil)
        }
    }

    final class Coordinator: NSObject, MLNMapViewDelegate {
        var lastRecenterRequest = 0
    }
}
