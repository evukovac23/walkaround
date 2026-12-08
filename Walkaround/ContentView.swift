import SwiftUI

struct ContentView: View {
    @State private var model = AppModel()
    @State private var recenterRequest = 0
    @State private var showsProgress = false
    @State private var showsSettings = false

    private var tracker: LocationTracker { model.tracker }

    var body: some View {
        ZStack(alignment: .bottom) {
            MapView(streets: model.streets,
                    streetsVersion: model.streetsVersion,
                    walkedLines: model.walkedLines,
                    walkedVersion: model.walkedVersion,
                    sights: model.sights,
                    visitedSightIDs: model.visitedSightIDs,
                    sightsVersion: model.sightsVersion,
                    recenterRequest: recenterRequest)
                .ignoresSafeArea()

            VStack(spacing: 12) {
                if let sight = model.justVisited {
                    StatusChip(text: "Visited \(sight.name)", systemImage: sight.symbol)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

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

                    MapButton(systemImage: "location.fill",
                              accessibilityLabel: "Center on my location") {
                        recenterRequest += 1
                    }

                    MapButton(systemImage: "chart.bar.fill",
                              accessibilityLabel: "Your progress") {
                        showsProgress = true
                    }
                }
            }
            .padding()
        }
        .overlay(alignment: .topLeading) {
            MapButton(systemImage: "gearshape.fill", accessibilityLabel: "Settings") {
                showsSettings = true
            }
            .padding(.leading)
        }
        .overlay {
            if let award = model.pendingAwards.first {
                AwardPopup(award: award) {
                    withAnimation { model.dismissAward() }
                }
                .id(award.id)
                .transition(.opacity)
            }
        }
        .animation(.easeInOut, value: model.pendingAwards.first?.id)
        .animation(.easeInOut, value: model.justVisited?.id)
        .sensoryFeedback(.success, trigger: model.justVisited?.id) { _, new in new != nil }
        .onAppear { tracker.requestPermission() }
        .sheet(isPresented: $showsProgress) {
            ProgressScreen(model: model)
        }
        .sheet(isPresented: $showsSettings) {
            SettingsScreen(model: model)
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
