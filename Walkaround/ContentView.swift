import SwiftUI

struct ContentView: View {
    @State private var model = AppModel.shared
    @State private var recenterRequest = 0
    @State private var showsProgress = false
    @State private var showsSettings = false
    @State private var isDrawing = false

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
                    recenterRequest: recenterRequest,
                    isDrawing: isDrawing,
                    drawnLines: model.drawnLines,
                    drawnVersion: model.drawnVersion,
                    onDraw: { path, tolerance in model.addDrawnLine(path, tolerance: tolerance) })
                .ignoresSafeArea()

            if isDrawing {
                drawingControls
            } else {
                walkControls
            }
        }
        .overlay(alignment: .topLeading) {
            if !isDrawing {
                VStack(spacing: 12) {
                    MapButton(systemImage: "gearshape.fill", accessibilityLabel: "Settings") {
                        showsSettings = true
                    }
                    MapButton(systemImage: "pencil", accessibilityLabel: "Draw streets you walked") {
                        isDrawing = true
                    }
                }
                .padding(.leading)
            }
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
        .animation(.easeInOut, value: isDrawing)
        .sensoryFeedback(.success, trigger: model.justVisited?.id) { _, new in new != nil }
        .sensoryFeedback(.selection, trigger: model.drawnVersion) { _, _ in isDrawing }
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

    /// Shown while drawing over streets walked before.
    private var drawingControls: some View {
        VStack(spacing: 12) {
            StatusChip(text: model.hasDrawnLines
                       ? "\(ProgressScreen.distance(model.drawnLength)) of streets drawn over"
                       : "Draw with one finger along streets you already walked. Move the map with two fingers.",
                       systemImage: "pencil")

            HStack(spacing: 12) {
                Button("Cancel") {
                    model.discardDrawing()
                    isDrawing = false
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(.systemGray))
                .controlSize(.large)

                MapButton(systemImage: "arrow.uturn.backward", accessibilityLabel: "Undo last line") {
                    model.undoDrawnLine()
                }
                .disabled(!model.hasDrawnLines)

                Button {
                    model.saveDrawing()
                    isDrawing = false
                } label: {
                    Label("Save", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(model.drawnLength == 0)
            }
        }
        .padding()
    }

    private var walkControls: some View {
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
