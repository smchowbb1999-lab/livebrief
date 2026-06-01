import SwiftUI

@main
struct LiveBriefApp: App {
    @StateObject private var store = LiveBriefStore()

    var body: some Scene {
        WindowGroup {
            ContentView(store: store)
        }
    }
}
