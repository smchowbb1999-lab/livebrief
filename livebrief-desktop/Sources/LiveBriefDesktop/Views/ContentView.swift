import SwiftUI

enum SidebarSelection: String, CaseIterable, Identifiable {
    case capture
    case notes
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .capture:
            return "Capture"
        case .notes:
            return "Notes"
        case .settings:
            return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .capture:
            return "waveform"
        case .notes:
            return "doc.text"
        case .settings:
            return "gearshape"
        }
    }
}

struct ContentView: View {
    @ObservedObject var store: LiveBriefDesktopStore
    @State private var selection: SidebarSelection = .capture

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                ForEach(SidebarSelection.allCases) { item in
                    Label(item.title, systemImage: item.systemImage)
                        .tag(item)
                }
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            switch selection {
            case .capture:
                CaptureView(store: store)
            case .notes:
                NotesView(store: store)
            case .settings:
                SettingsView(store: store)
            }
        }
    }
}
