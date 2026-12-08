import SwiftUI

struct ContentView: View {
    @State private var tracker = LocationTracker()

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "figure.walk")
                .font(.system(size: 48))
                .foregroundStyle(.tint)

            if let location = tracker.lastLocation {
                Text(String(format: "%.5f, %.5f", location.coordinate.latitude, location.coordinate.longitude))
                    .font(.body.monospacedDigit())
            }

            if tracker.isDenied {
                Text("Location access is off. Enable it in Settings to track walks.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
            }

            Button(tracker.isTracking ? "Stop walk" : "Start walk") {
                tracker.isTracking ? tracker.stopTracking() : tracker.startTracking()
            }
            .buttonStyle(.borderedProminent)
            .disabled(tracker.isDenied)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
