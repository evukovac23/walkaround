import SwiftUI

struct ContentView: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "figure.walk")
                .font(.system(size: 48))
                .foregroundStyle(.tint)
            Text("Walkaround")
                .font(.largeTitle.bold())
        }
    }
}

#Preview {
    ContentView()
}
