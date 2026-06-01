import AppKit
import SwiftUI

struct NotesView: View {
    @ObservedObject var store: LiveBriefDesktopStore
    @State private var selectedBriefID: Brief.ID?

    var selectedBrief: Brief? {
        store.savedBriefs.first { $0.id == selectedBriefID } ?? store.savedBriefs.first
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedBriefID) {
                ForEach(store.savedBriefs) { brief in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(brief.title)
                            .lineLimit(1)
                        Text(brief.recordingPath == nil ? "\(brief.transcript.count) segments" : "\(brief.transcript.count) segments + recording")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(brief.id as Brief.ID?)
                    .contextMenu {
                        Button("Delete", role: .destructive) {
                            store.deleteBrief(brief)
                        }
                    }
                }
            }
            .overlay {
                if store.savedBriefs.isEmpty {
                    ContentUnavailableView("No Notes", systemImage: "doc.text.magnifyingglass")
                }
            }
        } detail: {
            if let brief = selectedBrief {
                BriefDetailView(brief: brief)
            } else {
                ContentUnavailableView("No Note Selected", systemImage: "doc.text")
            }
        }
        .navigationTitle("Notes")
    }
}

private struct BriefDetailView: View {
    var brief: Brief

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let recordingPath = brief.recordingPath {
                    OutputPanel(title: "Recording", systemImage: "waveform.circle") {
                        HStack(spacing: 10) {
                            Text(recordingPath)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .textSelection(.enabled)

                            Spacer()

                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: recordingPath)])
                            } label: {
                                Label("Reveal", systemImage: "finder")
                            }
                        }
                    }
                }

                OutputPanel(title: "Summary", systemImage: "list.bullet.rectangle") {
                    Text(brief.summary.isEmpty ? "No summary generated." : brief.summary)
                        .foregroundStyle(brief.summary.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                }

                OutputPanel(title: "Transcript", systemImage: "quote.bubble") {
                    if brief.transcript.isEmpty {
                        Text("No transcript captured.")
                            .foregroundStyle(.secondary)
                    } else {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(brief.transcript) { segment in
                                TranscriptRow(segment: segment)
                                if segment.id != brief.transcript.last?.id {
                                    Divider()
                                }
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .navigationTitle(brief.title)
    }
}
