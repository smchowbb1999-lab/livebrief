import SwiftUI

struct ContentView: View {
    @ObservedObject var store: LiveBriefStore

    var body: some View {
        TabView {
            NavigationStack {
                CaptureView(store: store)
            }
            .tabItem {
                Label("Capture", systemImage: "waveform")
            }

            NavigationStack {
                NotesView(store: store)
            }
            .tabItem {
                Label("Notes", systemImage: "doc.text")
            }

            NavigationStack {
                SettingsView(store: store)
            }
            .tabItem {
                Label("Settings", systemImage: "gearshape")
            }
        }
    }
}

#Preview {
    ContentView(store: LiveBriefStore())
}
