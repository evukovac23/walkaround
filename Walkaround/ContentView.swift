import SwiftUI

struct ContentView: View {
    @State private var model = AppModel()
    @State private var recenterRequest = 0
    @State private var showsProgress = false

    private var tracker: LocationTracker { model.tracker }

    var body: some View {
        ZStack(alignment: .bottom) {
            MapView(streets: model.streets,
                    streetsVersion: model.streetsVersion,
                    walkedLines: model.walkedLines,
                    walkedVersion: model.walkedVersion,
                    recenterRequest: recenterRequest)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                if model.isDownloading {
                    StatusChip(text: "Downloading streets…", showsProgress: true)
                } else if model.isWaitingForStreetServer {
                    StatusChip(text: "Could not download streets. Trying again soon – your walk is still recorded.")
                }

                if tracker.isTracking, let mode = model.currentMode, !model.counts(mode) {
                    StatusChip(text: mode == .cycling
                               ? "Cycling – streets are not counted"
                               : "Driving – streets are not counted",
                               systemImage: mode == .cycling ? "bicycle" : "car.fill")
                }

                if tracker.isDenied {
                    StatusChip(text: "Location access is off. Enable it in Settings to track walks.")
                }

                HStack(spacing: 12) {
                    Button {
                        model.toggleWalk()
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
                    .accessibilityLabel("Center on my location")

                    Button {
                        showsProgress = true
                    } label: {
                        Image(systemName: "chart.bar.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("Progress and settings")
                }
            }
            .padding()
        }
        .onAppear { tracker.requestPermission() }
        .sheet(isPresented: $showsProgress) {
            ProgressScreen(model: model)
        }
        .alert("Something went wrong",
               isPresented: Binding(get: { model.errorMessage != nil },
                                    set: { if !$0 { model.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }
}

private struct StatusChip: View {
    let text: String
    var showsProgress = false
    var systemImage: String?

    var body: some View {
        HStack(spacing: 8) {
            if showsProgress {
                ProgressView()
            }
            if let systemImage {
                Image(systemName: systemImage)
            }
            Text(text)
                .font(.footnote)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
    }
}

#Preview {
    ContentView()
}
