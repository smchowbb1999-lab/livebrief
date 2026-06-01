import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
}

@main
struct LiveBriefDesktopApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = LiveBriefDesktopStore()

    var body: some Scene {
        WindowGroup("LiveBrief Desktop") {
            ContentView(store: store)
                .frame(minWidth: 980, minHeight: 680)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Start Capture") {
                    store.startCapture()
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(!store.canStart)

                Button("Stop Capture") {
                    store.stopCapture()
                }
                .keyboardShortcut(".", modifiers: [.command])
                .disabled(!store.isCapturing)
            }
        }

        Settings {
            SettingsView(store: store)
        }
    }
}
