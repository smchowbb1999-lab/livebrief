import SwiftUI
import UniformTypeIdentifiers

struct CaptureView: View {
    @ObservedObject var store: LiveBriefDesktopStore
    @State private var isImportingAudio = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    metrics
                    permissionNote
                    output
                }
                .padding(20)
            }
        }
        .navigationTitle("Capture")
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
                store.setError(error.localizedDescription)
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: 10) {
            Picker("Mode", selection: $store.settings.captureMode) {
                ForEach(CaptureMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 330)
            .disabled(store.isCapturing)

            Button {
                store.startCapture()
            } label: {
                Label("Start", systemImage: "record.circle")
            }
            .buttonStyle(.borderedProminent)
            .disabled(!store.canStart)

            Button {
                store.stopCapture()
            } label: {
                Label("Stop", systemImage: "stop.circle")
            }
            .disabled(!store.isCapturing)

            Button {
                isImportingAudio = true
            } label: {
                Label("Import Audio", systemImage: "folder")
            }
            .disabled(store.isCapturing)

            Toggle(isOn: $store.settings.saveRecordings) {
                Label("Save Recording", systemImage: "waveform.circle")
            }
            .toggleStyle(.switch)
            .disabled(store.isCapturing)

            Button {
                store.revealRecording()
            } label: {
                Label("Reveal", systemImage: "finder")
            }
            .disabled(!store.canRevealRecording)

            Spacer()

            Button {
                store.copyMarkdown()
            } label: {
                Label("Copy Markdown", systemImage: "doc.on.doc")
            }
            .disabled(store.currentBrief.transcript.isEmpty && store.currentBrief.summary.isEmpty)
        }
        .padding(12)
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(store.currentBrief.sourceName)
                    .font(.title2.weight(.semibold))
                Text(store.statusMessage)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            StatusBadge(state: store.captureState)
        }
        .padding(14)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 8))
    }

    private var metrics: some View {
        HStack(spacing: 12) {
            MetricTile(title: "Mode", value: store.settings.captureMode.title, systemImage: "slider.horizontal.3")
            MetricTile(title: "Segments", value: "\(store.currentBrief.transcript.count)", systemImage: "text.bubble")
            MetricTile(title: "Chunk", value: "\(store.settings.chunkSeconds)s", systemImage: "timer")
            MetricTile(title: "Summary", value: store.settings.summaryProvider.title, systemImage: "sparkles")
            MetricTile(title: "Recording", value: store.settings.saveRecordings ? "On" : "Off", systemImage: "waveform.circle")
        }
    }

    private var permissionNote: some View {
        OutputPanel(title: "Desktop Capture", systemImage: "macwindow.and.cursorarrow") {
            Text("System Audio hears app playback, Microphone hears you, and Conference uses both for live notes. Save Recording stores an .m4a file in Music/LiveBrief Recordings when you stop. Protected media and no-recording terms still apply.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var output: some View {
        HStack(alignment: .top, spacing: 16) {
            OutputPanel(title: "Rolling Summary", systemImage: "list.bullet.rectangle") {
                ScrollView {
                    Text(store.currentBrief.summary.isEmpty ? "No summary yet." : store.currentBrief.summary)
                        .foregroundStyle(store.currentBrief.summary.isEmpty ? .secondary : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 260)
            }

            OutputPanel(title: "Transcript", systemImage: "quote.bubble") {
                ScrollView {
                    if store.currentBrief.transcript.isEmpty {
                        Text("No transcript yet.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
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
                .frame(minHeight: 260)
            }
        }
    }
}
