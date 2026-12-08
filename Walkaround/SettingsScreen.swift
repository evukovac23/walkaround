import SwiftUI

/// Choices about how walks are tracked.
struct SettingsScreen: View {
    @Bindable var model: AppModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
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
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
