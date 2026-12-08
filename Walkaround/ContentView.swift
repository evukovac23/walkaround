import SwiftUI

struct ContentView: View {
    @State private var tracker = LocationTracker()
    @State private var recenterRequest = 0

    var body: some View {
        ZStack(alignment: .bottom) {
            MapView(recenterRequest: recenterRequest)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                if tracker.isDenied {
                    Text("Location access is off. Enable it in Settings to track walks.")
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .padding(10)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                }

                HStack(spacing: 12) {
                    Button {
                        tracker.isTracking ? tracker.stopTracking() : tracker.startTracking()
                    } label: {
                        Label(tracker.isTracking ? "Stop walk" : "Start walk",
                              systemImage: tracker.isTracking ? "stop.fill" : "figure.walk")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tracker.isTracking ? .red : .accentColor)
                    .controlSize(.large)
                    .disabled(tracker.isDenied)

                    Button {
                        recenterRequest += 1
                    } label: {
                        Image(systemName: "location.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                }
            }
            .padding()
        }
        .onAppear { tracker.requestPermission() }
    }
}

#Preview {
    ContentView()
}
