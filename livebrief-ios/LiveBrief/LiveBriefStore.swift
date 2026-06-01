import Foundation

@MainActor
final class LiveBriefStore: ObservableObject {
    @Published var settings = AppSettings() {
        didSet {
            saveSettings()
        }
    }

    @Published var geminiAPIKey = ""
    @Published var deepSeekAPIKey = ""
    @Published private(set) var captureState = CaptureState.idle
    @Published private(set) var statusMessage = "Ready."
    @Published private(set) var currentBrief = Brief.empty()
    @Published private(set) var savedBriefs: [Brief] = []

    private let keychain = KeychainStore(service: "com.skyli.livebrief")
    private let recorder = AudioRecorder()
    private var rotationTask: Task<Void, Never>?
    private var processingTask: Task<Void, Never>?
    private var segmentStartedAt = Date()
    private var segmentCounter = 0

    private static let settingsKey = "livebrief.settings"
    private static let savedBriefsKey = "livebrief.savedBriefs"
    private static let geminiKeyAccount = "gemini.apiKey"
    private static let deepSeekKeyAccount = "deepseek.apiKey"

    init() {
        settings = Self.loadSettings()
        savedBriefs = Self.loadSavedBriefs()
        geminiAPIKey = keychain.read(Self.geminiKeyAccount) ?? ""
        deepSeekAPIKey = keychain.read(Self.deepSeekKeyAccount) ?? ""
    }

    var canStartRecording: Bool {
        captureState != .recording && captureState != .processing
    }

    var canStopRecording: Bool {
        captureState == .recording
    }

    var markdownText: String {
        currentBrief.markdown
    }

    func saveAPIKeys() {
        keychain.write(geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), account: Self.geminiKeyAccount)
        keychain.write(deepSeekAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), account: Self.deepSeekKeyAccount)
        statusMessage = "Settings saved."
    }

    func startRecording() {
        saveAPIKeys()
        guard hasGeminiKey else {
            captureState = .needsKey
            statusMessage = "Add a Google AI Studio key for Gemini transcription."
            return
        }

        Task {
            await beginRecording()
        }
    }

    func stopRecording() {
        guard captureState == .recording else { return }
        rotationTask?.cancel()
        rotationTask = nil

        let finalURL = recorder.stopRecording()
        let finalNumber = segmentCounter
        let finalStartedAt = segmentStartedAt
        captureState = .processing
        statusMessage = "Finishing final chunk..."

        if let finalURL {
            enqueueProcessing(url: finalURL, number: finalNumber, startedAt: finalStartedAt, forceSummary: true, saveAfterProcessing: true)
        } else {
            finishSession()
        }
    }

    func importAudio(from url: URL) {
        saveAPIKeys()
        guard hasGeminiKey else {
            captureState = .needsKey
            statusMessage = "Add a Google AI Studio key for Gemini transcription."
            return
        }

        Task {
            await processImportedAudio(url)
        }
    }

    func deleteBrief(_ brief: Brief) {
        savedBriefs.removeAll { $0.id == brief.id }
        saveBriefs()
    }

    func reportError(_ message: String) {
        captureState = .error
        statusMessage = message
    }

    func saveCurrentBrief() {
        guard !currentBrief.transcript.isEmpty || !currentBrief.summary.isEmpty else { return }
        currentBrief.updatedAt = Date()
        if let index = savedBriefs.firstIndex(where: { $0.id == currentBrief.id }) {
            savedBriefs[index] = currentBrief
        } else {
            savedBriefs.insert(currentBrief, at: 0)
        }
        saveBriefs()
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

    private func beginRecording() async {
        let granted = await recorder.requestPermission()
        guard granted else {
            captureState = .error
            statusMessage = "Microphone access was denied."
            return
        }

        resetSession(sourceName: "Microphone recording")
        do {
            try startNewSegment()
            captureState = .recording
            statusMessage = "Listening..."
            scheduleRotation()
        } catch {
            captureState = .error
            statusMessage = error.localizedDescription
        }
    }

    private func resetSession(sourceName: String) {
        segmentCounter = 0
        currentBrief = Brief.empty(sourceName: sourceName)
        currentBrief.title = titleForNewBrief(sourceName: sourceName)
        statusMessage = "Ready."
    }

    private func titleForNewBrief(sourceName: String) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return "\(sourceName) - \(formatter.string(from: Date()))"
    }

    private func startNewSegment() throws {
        segmentCounter += 1
        segmentStartedAt = Date()
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("livebrief-\(UUID().uuidString)")
            .appendingPathExtension("m4a")
        try recorder.startRecording(to: url)
    }

    private func scheduleRotation() {
        rotationTask?.cancel()
        let seconds = max(10, settings.chunkSeconds)
        rotationTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            await self?.rotateSegment()
        }
    }

    private func rotateSegment() {
        guard captureState == .recording else { return }

        let finishedURL = recorder.stopRecording()
        let finishedNumber = segmentCounter
        let finishedStartedAt = segmentStartedAt

        do {
            try startNewSegment()
            scheduleRotation()
        } catch {
            captureState = .error
            statusMessage = error.localizedDescription
            return
        }

        if let finishedURL {
            enqueueProcessing(url: finishedURL, number: finishedNumber, startedAt: finishedStartedAt, forceSummary: false)
        }
    }

    private func enqueueProcessing(
        url: URL,
        number: Int,
        startedAt: Date,
        forceSummary: Bool,
        saveAfterProcessing: Bool = false
    ) {
        let previousTask = processingTask
        processingTask = Task { [weak self] in
            await previousTask?.value
            await self?.processSegment(url: url, number: number, startedAt: startedAt, forceSummary: forceSummary, saveAfterProcessing: saveAfterProcessing)
        }
    }

    private func processSegment(
        url: URL,
        number: Int,
        startedAt: Date,
        forceSummary: Bool,
        saveAfterProcessing: Bool
    ) async {
        let previousState = captureState
        if previousState != .recording {
            captureState = .processing
        }
        statusMessage = "Transcribing chunk \(number)..."

        do {
            let text = try await GeminiClient(
                apiKey: geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                model: settings.transcriptModel
            ).transcribeAudio(fileURL: url, mimeType: "audio/mp4", outputLanguage: settings.outputLanguage)

            if !text.isEmpty {
                currentBrief.transcript.append(TranscriptSegment(number: number, startedAt: startedAt, text: text))
                currentBrief.updatedAt = Date()
                if shouldSummarize(force: forceSummary) {
                    await updateSummary()
                }
            }

            if saveAfterProcessing {
                finishSession()
            } else if previousState == .recording {
                captureState = .recording
                statusMessage = text.isEmpty ? "Listening. Chunk \(number) had no speech." : "Listening. Chunk \(number) transcribed."
            } else {
                captureState = .processing
                statusMessage = text.isEmpty ? "Chunk \(number) had no speech." : "Chunk \(number) transcribed."
            }
        } catch {
            captureState = .error
            statusMessage = error.localizedDescription
        }

        try? FileManager.default.removeItem(at: url)
    }

    private func processImportedAudio(_ url: URL) async {
        let didStartAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didStartAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        resetSession(sourceName: url.lastPathComponent)
        captureState = .processing
        statusMessage = "Transcribing imported audio..."

        do {
            let text = try await GeminiClient(
                apiKey: geminiAPIKey.trimmingCharacters(in: .whitespacesAndNewlines),
                model: settings.transcriptModel
            ).transcribeAudio(fileURL: url, mimeType: mimeType(for: url), outputLanguage: settings.outputLanguage)

            if !text.isEmpty {
                currentBrief.transcript = [TranscriptSegment(number: 1, startedAt: Date(), text: text)]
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
            .map { "[\($0.timeLabel)] \($0.text)" }
            .joined(separator: "\n\n")

        let tail = String(transcriptText.suffix(12_000))
        return [
            "Output language: \(settings.outputLanguage.rawValue).",
            "Create a concise rolling summary of this audio transcript.",
            "Keep it current, merge repeated points, and do not invent facts not present in the transcript.",
            "Use these sections: Summary, Key points, Names/topics, What changed recently.",
            "",
            tail
        ].joined(separator: "\n")
    }

    private func finishSession() {
        captureState = .stopped
        statusMessage = "Stopped. Notes are ready."
        saveCurrentBrief()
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
