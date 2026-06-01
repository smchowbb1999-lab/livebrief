import SwiftUI
import UniformTypeIdentifiers

struct CaptureView: View {
    @ObservedObject var store: LiveBriefStore
    @State private var isImportingAudio = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                metrics
                controls
                summary
                transcript
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("LiveBrief")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ShareLink(item: store.markdownText) {
                    Image(systemName: "square.and.arrow.up")
                }
                .disabled(store.currentBrief.transcript.isEmpty && store.currentBrief.summary.isEmpty)
            }
        }
        .fileImporter(
            isPresented: $isImportingAudio,
            allowedContentTypes: [.audio],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    store.importAudio(from: url)
                }
            case .failure(let error):
                store.reportError(error.localizedDescription)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.currentBrief.sourceName)
                    .font(.title2.weight(.semibold))
                    .lineLimit(2)
                Text(store.statusMessage)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            StatusBadge(state: store.captureState)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private var metrics: some View {
        HStack(spacing: 10) {
            MetricTile(title: "Segments", value: "\(store.currentBrief.transcript.count)", systemImage: "text.bubble")
            MetricTile(title: "Chunk", value: "\(store.settings.chunkSeconds)s", systemImage: "timer")
            MetricTile(title: "Summary", value: store.settings.summaryProvider.title, systemImage: "sparkles")
        }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    store.startRecording()
                } label: {
                    Label("Record", systemImage: "record.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!store.canStartRecording)

                Button(role: .destructive) {
                    store.stopRecording()
                } label: {
                    Label("Stop", systemImage: "stop.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!store.canStopRecording)
            }

            HStack(spacing: 10) {
                Button {
                    isImportingAudio = true
                } label: {
                    Label("Import", systemImage: "folder")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(store.captureState == .recording || store.captureState == .processing)

                Button {
                    store.saveCurrentBrief()
                } label: {
                    Label("Save", systemImage: "tray.and.arrow.down")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(store.currentBrief.transcript.isEmpty && store.currentBrief.summary.isEmpty)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
    }

    private var summary: some View {
        OutputBlock(title: "Rolling Summary", systemImage: "list.bullet.rectangle") {
            Text(store.currentBrief.summary.isEmpty ? "No summary yet." : store.currentBrief.summary)
                .font(.body)
                .foregroundStyle(store.currentBrief.summary.isEmpty ? .secondary : .primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var transcript: some View {
        OutputBlock(title: "Transcript", systemImage: "quote.bubble") {
            if store.currentBrief.transcript.isEmpty {
                Text("No transcript yet.")
                    .foregroundStyle(.secondary)
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(store.currentBrief.transcript) { segment in
                        TranscriptRow(segment: segment)
                        if segment.id != store.currentBrief.transcript.last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        CaptureView(store: LiveBriefStore())
    }
}
