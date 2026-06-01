import AppKit
import Foundation

@MainActor
final class LiveBriefDesktopStore: ObservableObject {
    @Published var settings = AppSettings() {
        didSet { saveSettings() }
    }
    @Published var geminiAPIKey = ""
    @Published var deepSeekAPIKey = ""
    @Published private(set) var captureState = CaptureState.idle
    @Published private(set) var statusMessage = "Ready."
    @Published private(set) var currentBrief = Brief.empty()
    @Published private(set) var savedBriefs: [Brief] = []
    @Published private(set) var lastRecordingURL: URL?

    private let keychain = KeychainStore(service: "com.skyli.livebriefdesktop")
    private let systemCapture = SystemAudioCapture()
    private let microphoneCapture = MicrophoneAudioCapture()
    private var processingTask: Task<Void, Never>?
    private var recordingChunks: [RecordingChunk] = []
    private var activeCaptureMode: CaptureMode?
    private var shouldSaveCurrentRecording = false
    private var isFinishingSession = false

    private static let settingsKey = "livebrief.desktop.settings"
    private static let savedBriefsKey = "livebrief.desktop.savedBriefs"
    private static let geminiKeyAccount = "gemini.apiKey"
    private static let deepSeekKeyAccount = "deepseek.apiKey"

    init() {
        settings = Self.loadSettings()
        savedBriefs = Self.loadSavedBriefs()
        geminiAPIKey = keychain.read(Self.geminiKeyAccount) ?? ""
        deepSeekAPIKey = keychain.read(Self.deepSeekKeyAccount) ?? ""
    }

    var isCapturing: Bool {
        captureState == .recording
    }

    var canStart: Bool {
        captureState != .recording && captureState != .processing
    }

    var canRevealRecording: Bool {
        recordingURLToReveal != nil
    }

    var markdownText: String {
        currentBrief.markdown
    }

    func saveAPIKeys() {
        keychain.write(geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), account: Self.geminiKeyAccount)
        keychain.write(deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), account: Self.deepSeekKeyAccount)
        statusMessage = "Settings saved."
    }

    func startCapture() {
        saveAPIKeys()
        guard hasGeminiKey else {
            captureState = .needsKey
            statusMessage = "Add a Google AI Studio key for Gemini transcription."
            return
        }

        let mode = settings.captureMode
        resetSession(sourceName: mode.sourceName)
        activeCaptureMode = mode
        shouldSaveCurrentRecording = settings.saveRecordings
        captureState = .processing
        statusMessage = permissionMessage(for: mode)

        Task {
            do {
                try await start(mode: mode)
                captureState = .recording
                statusMessage = recordingStatusMessage(for: mode)
            } catch {
                captureState = .needsPermission
                activeCaptureMode = nil
                shouldSaveCurrentRecording = false
                statusMessage = error.localizedDescription
            }
        }
    }

    func startSystemAudio() {
        settings.captureMode = .systemAudio
        startCapture()
    }

    func stopCapture() {
        guard captureState == .recording || captureState == .processing else { return }
        let mode = activeCaptureMode ?? settings.captureMode
        captureState = .processing
        statusMessage = "Stopping capture..."

        Task {
            let finalChunks = await stop(mode: mode)
            if finalChunks.isEmpty {
                finishSession()
            } else {
                for (index, chunk) in finalChunks.enumerated() {
                    let isLast = index == finalChunks.count - 1
                    enqueue(chunk: chunk, forceSummary: isLast, saveAfterProcessing: isLast)
                }
            }
        }
    }

    func stopSystemAudio() {
        stopCapture()
    }

    func importAudio(from url: URL) {
        saveAPIKeys()
        guard hasGeminiKey else {
            captureState = .needsKey
            statusMessage = "Add a Google AI Studio key for Gemini transcription."
            return
        }

        resetSession(sourceName: url.lastPathComponent)
        activeCaptureMode = nil
        shouldSaveCurrentRecording = false
        captureState = .processing
        statusMessage = "Transcribing imported audio..."

        Task {
            await processImportedAudio(url)
        }
    }

    func copyMarkdown() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdownText, forType: .string)
        statusMessage = "Markdown copied."
    }

    func saveCurrentBrief() {
        guard !currentBrief.transcript.isEmpty || !currentBrief.summary.isEmpty || currentBrief.recordingPath != nil else { return }
        currentBrief.updatedAt = Date()
        if let index = savedBriefs.firstIndex(where: { $0.id == currentBrief.id }) {
            savedBriefs[index] = currentBrief
        } else {
            savedBriefs.insert(currentBrief, at: 0)
        }
        saveBriefs()
    }

    func deleteBrief(_ brief: Brief) {
        savedBriefs.removeAll { $0.id == brief.id }
        saveBriefs()
    }

    func setError(_ message: String) {
        captureState = .error
        statusMessage = message
    }

    func revealRecording() {
        guard let url = recordingURLToReveal else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func start(mode: CaptureMode) async throws {
        switch mode {
        case .systemAudio:
            try await startSystemCapture()
        case .microphone:
            try await startMicrophoneCapture()
        case .conference:
            try await startSystemCapture()
            do {
                try await startMicrophoneCapture()
            } catch {
                if let chunk = await systemCapture.stop() {
                    try? FileManager.default.removeItem(at: chunk.fileURL)
                }
                throw error
            }
        }
    }

    private func stop(mode: CaptureMode) async -> [AudioChunk] {
        let chunks: [AudioChunk?]
        switch mode {
        case .systemAudio:
            chunks = [await systemCapture.stop()]
        case .microphone:
            chunks = [await microphoneCapture.stop()]
        case .conference:
            async let systemChunk = systemCapture.stop()
            async let microphoneChunk = microphoneCapture.stop()
            chunks = await [systemChunk, microphoneChunk]
        }

        return chunks.compactMap { $0 }.sorted { $0.startedAt < $1.startedAt }
    }

    private func startSystemCapture() async throws {
        try await systemCapture.start(
            chunkSeconds: settings.chunkSeconds,
            onChunkReady: { [weak self] chunk in
                Task { @MainActor in
                    self?.enqueue(chunk: chunk, forceSummary: false)
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    self?.captureState = .error
                    self?.statusMessage = message
                }
            }
        )
    }

    private func startMicrophoneCapture() async throws {
        try await microphoneCapture.start(
            chunkSeconds: settings.chunkSeconds,
            onChunkReady: { [weak self] chunk in
                Task { @MainActor in
                    self?.enqueue(chunk: chunk, forceSummary: false)
                }
            },
            onError: { [weak self] message in
                Task { @MainActor in
                    self?.captureState = .error
                    self?.statusMessage = message
                }
            }
        )
    }

    private var hasGeminiKey: Bool {
        !geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasSummaryKey: Bool {
        switch settings.summaryProvider {
        case .deepSeek:
            return !deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .gemini:
            return hasGeminiKey
        }
    }

    private var recordingURLToReveal: URL? {
        if let lastRecordingURL {
            return lastRecordingURL
        }
        guard let recordingPath = currentBrief.recordingPath else { return nil }
        return URL(fileURLWithPath: recordingPath)
    }

    private func resetSession(sourceName: String) {
        currentBrief = Brief.empty(sourceName: sourceName)
        currentBrief.title = titleForNewBrief(sourceName: sourceName)
        recordingChunks = []
        lastRecordingURL = nil
        shouldSaveCurrentRecording = false
        isFinishingSession = false
        statusMessage = "Ready."
    }

    private func titleForNewBrief(sourceName: String) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "\(sourceName) - \(formatter.string(from: Date()))"
    }

    private func permissionMessage(for mode: CaptureMode) -> String {
        switch mode {
        case .systemAudio:
            return "Requesting Screen & System Audio Recording permission..."
        case .microphone:
            return "Requesting Microphone permission..."
        case .conference:
            return "Requesting Screen & System Audio Recording and Microphone permissions..."
        }
    }

    private func recordingStatusMessage(for mode: CaptureMode) -> String {
        let suffix = shouldSaveCurrentRecording ? " Recording will be saved when you stop." : ""
        switch mode {
        case .systemAudio:
            return "Capturing system audio. Play audio in Chrome, Zoom, or another app.\(suffix)"
        case .microphone:
            return "Capturing microphone audio. Speak normally near your selected input.\(suffix)"
        case .conference:
            return "Capturing system audio and microphone audio for live conference notes.\(suffix)"
        }
    }

    private func enqueue(chunk: AudioChunk, forceSummary: Bool, saveAfterProcessing: Bool = false) {
        let previousTask = processingTask
        processingTask = Task { [weak self] in
            await previousTask?.value
            await self?.process(chunk: chunk, forceSummary: forceSummary, saveAfterProcessing: saveAfterProcessing)
        }
    }

    private func process(chunk: AudioChunk, forceSummary: Bool, saveAfterProcessing: Bool) async {
        let wasRecording = captureState == .recording
        let shouldKeepRecordingChunk = shouldSaveCurrentRecording && activeCaptureMode != nil
        if shouldKeepRecordingChunk {
            recordingChunks.append(RecordingChunk(fileURL: chunk.fileURL, startedAt: chunk.startedAt))
        }
        defer {
            if !shouldKeepRecordingChunk {
                try? FileManager.default.removeItem(at: chunk.fileURL)
            }
        }

        if !wasRecording {
            captureState = .processing
        }
        statusMessage = "Transcribing chunk \(chunk.number)..."

        do {
            let text = try await GeminiClient(
                apiKey: geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                model: settings.transcriptModel
            ).transcribeAudio(fileURL: chunk.fileURL, mimeType: chunk.mimeType, outputLanguage: settings.outputLanguage)

            if !text.isEmpty {
                currentBrief.transcript.append(TranscriptSegment(number: chunk.number, startedAt: chunk.startedAt, text: text, source: chunk.source))
                currentBrief.transcript.sort { $0.startedAt < $1.startedAt }
                currentBrief.updatedAt = Date()
                if shouldSummarize(force: forceSummary) {
                    await updateSummary()
                }
            }

            if saveAfterProcessing {
                finishSession()
            } else if wasRecording {
                captureState = .recording
                statusMessage = text.isEmpty ? "Capturing. \(chunk.source.label) chunk \(chunk.number) had no speech." : "Capturing. \(chunk.source.label) chunk \(chunk.number) transcribed."
            } else {
                captureState = .processing
                statusMessage = text.isEmpty ? "\(chunk.source.label) chunk \(chunk.number) had no speech." : "\(chunk.source.label) chunk \(chunk.number) transcribed."
            }
        } catch {
            captureState = .error
            statusMessage = error.localizedDescription
        }
    }

    private func processImportedAudio(_ url: URL) async {
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let text = try await GeminiClient(
                apiKey: geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                model: settings.transcriptModel
            ).transcribeAudio(fileURL: url, mimeType: mimeType(for: url), outputLanguage: settings.outputLanguage)

            if !text.isEmpty {
                currentBrief.transcript = [TranscriptSegment(number: 1, startedAt: Date(), text: text, source: .importFile)]
                currentBrief.updatedAt = Date()
                await updateSummary()
            }
            finishSession()
        } catch {
            captureState = .error
            statusMessage = error.localizedDescription
        }
    }

    private func updateSummary() async {
        guard hasSummaryKey else {
            statusMessage = "Transcript updated. Add a \(settings.summaryProvider.title) key to summarize."
            return
        }

        statusMessage = "Updating summary..."
        let prompt = summaryPrompt()

        do {
            switch settings.summaryProvider {
            case .deepSeek:
                currentBrief.summary = try await DeepSeekClient(
                    apiKey: deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                    model: settings.summaryModel
                ).summarize(prompt: prompt)
            case .gemini:
                currentBrief.summary = try await GeminiClient(
                    apiKey: geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                    model: settings.summaryModel
                ).summarize(prompt: prompt)
            }
            currentBrief.updatedAt = Date()
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    private func shouldSummarize(force: Bool) -> Bool {
        force || currentBrief.transcript.count % max(1, settings.summaryEvery) == 0
    }

    private func summaryPrompt() -> String {
        let transcriptText = currentBrief.transcript
            .map { "[\($0.timeLabel)] [\($0.source.label)] \($0.text)" }
            .joined(separator: "\n\n")

        return [
            "Output language: \(settings.outputLanguage.rawValue).",
            "Create a concise rolling summary of this live desktop audio transcript.",
            "When source labels are present, use them to distinguish the user's microphone from other system audio.",
            "Keep it current, merge repeated points, and do not invent facts not present in the transcript.",
            "Use these sections: Summary, Key points, Names/topics, What changed recently.",
            "",
            String(transcriptText.suffix(12_000))
        ].joined(separator: "\n")
    }

    private func finishSession() {
        guard !isFinishingSession else { return }
        isFinishingSession = true

        guard shouldSaveCurrentRecording, activeCaptureMode != nil, !recordingChunks.isEmpty else {
            completeSession(recordingURL: nil)
            return
        }

        let chunks = recordingChunks
        let outputURL = recordingOutputURL()
        captureState = .processing
        statusMessage = "Saving recording..."

        Task { [weak self] in
            do {
                try await AudioRecordingExporter.export(chunks: chunks, to: outputURL)
                self?.completeSession(recordingURL: outputURL)
            } catch {
                self?.cleanupRecordingChunks()
                self?.captureState = .error
                self?.statusMessage = error.localizedDescription
                self?.isFinishingSession = false
            }
        }
    }

    private func completeSession(recordingURL: URL?) {
        if let recordingURL {
            lastRecordingURL = recordingURL
            currentBrief.recordingPath = recordingURL.path
            statusMessage = "Stopped. Notes and recording are ready."
        } else {
            statusMessage = "Stopped. Notes are ready."
        }

        captureState = .stopped
        saveCurrentBrief()
        cleanupRecordingChunks()
        activeCaptureMode = nil
        shouldSaveCurrentRecording = false
        isFinishingSession = false
    }

    private func recordingOutputURL() -> URL {
        let folder = recordingsFolderURL()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let baseName = "LiveBrief \(currentBrief.sourceName) \(formatter.string(from: currentBrief.createdAt))"
        var candidate = folder.appendingPathComponent(baseName).appendingPathExtension("m4a")
        var copyNumber = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder
                .appendingPathComponent("\(baseName) \(copyNumber)")
                .appendingPathExtension("m4a")
            copyNumber += 1
        }
        return candidate
    }

    private func recordingsFolderURL() -> URL {
        let musicFolder = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music", isDirectory: true)
        return musicFolder.appendingPathComponent("LiveBrief Recordings", isDirectory: true)
    }

    private func cleanupRecordingChunks() {
        for chunk in recordingChunks {
            try? FileManager.default.removeItem(at: chunk.fileURL)
        }
        recordingChunks = []
    }

    private func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mp3":
            return "audio/mpeg"
        case "wav":
            return "audio/wav"
        case "m4a", "mp4":
            return "audio/mp4"
        case "webm":
            return "audio/webm"
        case "aac":
            return "audio/aac"
        case "flac":
            return "audio/flac"
        default:
            return "audio/mp4"
        }
    }

    private static func loadSettings() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: settingsKey),
              let settings = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    private func saveSettings() {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        UserDefaults.standard.set(data, forKey: Self.settingsKey)
    }

    private static func loadSavedBriefs() -> [Brief] {
        guard let data = UserDefaults.standard.data(forKey: savedBriefsKey),
              let briefs = try? JSONDecoder().decode([Brief].self, from: data) else {
            return []
        }
        return briefs
    }

    private func saveBriefs() {
        guard let data = try? JSONEncoder().encode(savedBriefs) else { return }
        UserDefaults.standard.set(data, forKey: Self.savedBriefsKey)
    }
}
