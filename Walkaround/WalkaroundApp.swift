import SwiftUI

@main
struct WalkaroundApp: App {
    @AppStorage(Appearance.storageKey) private var appearance = Appearance.system

    var body: some Scene {
        WindowGroup {
            ContentView()
                .onAppear { appearance.apply() }
        }
    }
}
