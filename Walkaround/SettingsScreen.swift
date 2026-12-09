import SwiftUI
import UniformTypeIdentifiers

/// A progress backup, saved to Files by the user.
struct ProgressDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Choices about how walks are tracked, privacy info and data deletion.
struct SettingsScreen: View {
    @Bindable var model: AppModel

    @Environment(\.dismiss) private var dismiss
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system
    @State private var confirmDeleteProgress = false
    @State private var confirmDeleteAll = false
    @State private var exportDocument: ProgressDocument?
    @State private var isExporting = false
    @State private var isImporting = false
    @State private var backupMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .onChange(of: appearance) { _, newValue in newValue.apply() }
                }

                Section {
                    Toggle(isOn: $model.countsCycling) {
                        Label("Cycling", systemImage: "bicycle")
                    }
                    Toggle(isOn: $model.countsDriving) {
                        Label("Driving", systemImage: "car.fill")
                    }
                } header: {
                    Text("Also count streets when")
                } footer: {
                    Text("Walking and running always count. Your iPhone's motion sensors and speed tell walking, cycling and driving apart; buses and trams count as driving. Changes apply from now on.")
                }

                privacySection
                dataSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .confirmationDialog("Delete walked streets?", isPresented: $confirmDeleteProgress,
                                titleVisibility: .visible) {
                Button("Delete walked streets", role: .destructive) {
                    model.deleteProgress()
                }
            } message: {
                Text("All streets will be empty again. Downloaded streets are kept. This cannot be undone.")
            }
            .confirmationDialog("Delete all data?", isPresented: $confirmDeleteAll,
                                titleVisibility: .visible) {
                Button("Delete all data", role: .destructive) {
                    model.deleteAllData()
                }
            } message: {
                Text("Your walked streets and all downloaded streets will be removed from this iPhone. This cannot be undone.")
            }
        }
    }

    private var privacySection: some View {
        Section("Privacy") {
            Label("No account, no login, no analytics.", systemImage: "person.crop.circle.badge.xmark")
            Label("Your walks are stored only on this iPhone. The GPS track itself is never saved, only which parts of streets you walked and the day each street was completed.",
                  systemImage: "iphone")
            Label("Streets are read from the same OpenFreeMap map tiles that draw the map. No other service is contacted.",
                  systemImage: "map")
            Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                Label("Map data © OpenStreetMap contributors", systemImage: "info.circle")
            }
        }
    }

    private var dataSection: some View {
        Group {
            Section {
                Button("Export walked streets") {
                    do {
                        exportDocument = ProgressDocument(data: try model.exportProgress())
                        isExporting = true
                    } catch {
                        backupMessage = "Could not export: \(error.localizedDescription)"
                    }
                }
                Button("Import walked streets") { isImporting = true }
            } header: {
                Text("Backup")
            } footer: {
                Text("Saves your progress as a file you keep yourself, for example in Files or iCloud Drive, so it survives deleting the app. Nothing is sent anywhere. Importing adds to what you have and never removes anything.")
            }
            Section("Your data") {
                Button("Delete walked streets", role: .destructive) { confirmDeleteProgress = true }
                Button("Delete all data", role: .destructive) { confirmDeleteAll = true }
            }
        }
        .fileExporter(isPresented: $isExporting, document: exportDocument,
                      contentType: .json, defaultFilename: "Walkaround progress") { result in
            if case .failure(let error) = result {
                backupMessage = "Could not export: \(error.localizedDescription)"
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                try model.importProgress(Data(contentsOf: url))
                backupMessage = "Progress imported."
            } catch {
                backupMessage = "Could not import: \(error.localizedDescription)"
            }
        }
        .alert("Backup", isPresented: Binding(get: { backupMessage != nil },
                                              set: { if !$0 { backupMessage = nil } })) {
            Button("OK") {}
        } message: {
            Text(backupMessage ?? "")
        }
    }
}
