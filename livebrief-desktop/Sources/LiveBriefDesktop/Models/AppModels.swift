import Foundation

enum SummaryProvider: String, CaseIterable, Codable, Identifiable {
    case deepSeek = "deepseek"
    case gemini

    var id: String { rawValue }

    var title: String {
        switch self {
        case .deepSeek:
            return "DeepSeek"
        case .gemini:
            return "Gemini"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepSeek:
            return "deepseek-v4-flash"
        case .gemini:
            return "gemini-3-flash-lite"
        }
    }
}

enum OutputLanguage: String, CaseIterable, Codable, Identifiable {
    case traditionalChinese = "Traditional Chinese"
    case english = "English"
    case simplifiedChinese = "Simplified Chinese"

    var id: String { rawValue }
}

enum CaptureMode: String, CaseIterable, Codable, Identifiable {
    case systemAudio
    case microphone
    case conference

    var id: String { rawValue }

    var title: String {
        switch self {
        case .systemAudio:
            return "System Audio"
        case .microphone:
            return "Microphone"
        case .conference:
            return "Conference"
        }
    }

    var sourceName: String {
        switch self {
        case .systemAudio:
            return "System audio"
        case .microphone:
            return "Microphone"
        case .conference:
            return "Conference"
        }
    }
}

enum AudioSource: String, Codable, Sendable {
    case system
    case microphone
    case importFile

    var label: String {
        switch self {
        case .system:
            return "System"
        case .microphone:
            return "Mic"
        case .importFile:
            return "Import"
        }
    }
}

struct AppSettings: Codable, Equatable {
    var captureMode = CaptureMode.systemAudio
    var transcriptModel = "gemini-3-flash-lite"
    var summaryProvider = SummaryProvider.deepSeek
    var summaryModel = SummaryProvider.deepSeek.defaultModel
    var outputLanguage = OutputLanguage.traditionalChinese
    var chunkSeconds = 30
    var summaryEvery = 2
    var saveRecordings = false

    init() {}

    private enum CodingKeys: String, CodingKey {
        case captureMode
        case transcriptModel
        case summaryProvider
        case summaryModel
        case outputLanguage
        case chunkSeconds
        case summaryEvery
        case saveRecordings
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        captureMode = try container.decodeIfPresent(CaptureMode.self, forKey: .captureMode) ?? .systemAudio
        transcriptModel = try container.decodeIfPresent(String.self, forKey: .transcriptModel) ?? "gemini-3-flash-lite"
        summaryProvider = try container.decodeIfPresent(SummaryProvider.self, forKey: .summaryProvider) ?? .deepSeek
        summaryModel = try container.decodeIfPresent(String.self, forKey: .summaryModel) ?? summaryProvider.defaultModel
        outputLanguage = try container.decodeIfPresent(OutputLanguage.self, forKey: .outputLanguage) ?? .traditionalChinese
        chunkSeconds = try container.decodeIfPresent(Int.self, forKey: .chunkSeconds) ?? 30
        summaryEvery = try container.decodeIfPresent(Int.self, forKey: .summaryEvery) ?? 2
        saveRecordings = try container.decodeIfPresent(Bool.self, forKey: .saveRecordings) ?? false
    }
}

struct TranscriptSegment: Identifiable, Codable, Equatable {
    var id = UUID()
    var number: Int
    var startedAt: Date
    var text: String
    var source: AudioSource = .system

    var timeLabel: String {
        Self.timeFormatter.string(from: startedAt)
    }

    init(id: UUID = UUID(), number: Int, startedAt: Date, text: String, source: AudioSource = .system) {
        self.id = id
        self.number = number
        self.startedAt = startedAt
        self.text = text
        self.source = source
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case number
        case startedAt
        case text
        case source
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        number = try container.decode(Int.self, forKey: .number)
        startedAt = try container.decode(Date.self, forKey: .startedAt)
        text = try container.decode(String.self, forKey: .text)
        source = try container.decodeIfPresent(AudioSource.self, forKey: .source) ?? .system
    }

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.timeStyle = .medium
        formatter.dateStyle = .none
        return formatter
    }()
}

struct Brief: Identifiable, Codable, Equatable {
    var id = UUID()
    var title: String
    var sourceName: String
    var createdAt: Date
    var updatedAt: Date
    var summary: String
    var transcript: [TranscriptSegment]
    var recordingPath: String?

    init(
        id: UUID = UUID(),
        title: String,
        sourceName: String,
        createdAt: Date,
        updatedAt: Date,
        summary: String,
        transcript: [TranscriptSegment],
        recordingPath: String? = nil
    ) {
        self.id = id
        self.title = title
        self.sourceName = sourceName
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.summary = summary
        self.transcript = transcript
        self.recordingPath = recordingPath
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case sourceName
        case createdAt
        case updatedAt
        case summary
        case transcript
        case recordingPath
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try container.decode(String.self, forKey: .title)
        sourceName = try container.decode(String.self, forKey: .sourceName)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        summary = try container.decode(String.self, forKey: .summary)
        transcript = try container.decode([TranscriptSegment].self, forKey: .transcript)
        recordingPath = try container.decodeIfPresent(String.self, forKey: .recordingPath)
    }

    static func empty(sourceName: String = "System audio") -> Brief {
        Brief(
            title: "LiveBrief Desktop",
            sourceName: sourceName,
            createdAt: Date(),
            updatedAt: Date(),
            summary: "",
            transcript: [],
            recordingPath: nil
        )
    }

    var markdown: String {
        let transcriptText = transcript
            .map { "[\($0.timeLabel)] [\($0.source.label)] \($0.text)" }
            .joined(separator: "\n\n")
        let recordingLine = recordingPath.map { "Recording: \($0)" } ?? "Recording: Not saved"

        return [
            "# \(title)",
            "",
            "Source: \(sourceName)",
            "Created: \(Self.dateFormatter.string(from: createdAt))",
            recordingLine,
            "",
            "## Rolling Summary",
            "",
            summary.isEmpty ? "No summary generated." : summary,
            "",
            "## Transcript",
            "",
            transcriptText.isEmpty ? "No transcript captured." : transcriptText
        ].joined(separator: "\n")
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}

enum CaptureState: Equatable {
    case idle
    case recording
    case processing
    case stopped
    case needsKey
    case needsPermission
    case error

    var title: String {
        switch self {
        case .idle:
            return "Idle"
        case .recording:
            return "Capturing"
        case .processing:
            return "Processing"
        case .stopped:
            return "Stopped"
        case .needsKey:
            return "Needs key"
        case .needsPermission:
            return "Needs permission"
        case .error:
            return "Error"
        }
    }
}

struct AudioChunk: Sendable {
    var number: Int
    var startedAt: Date
    var fileURL: URL
    var mimeType: String
    var source: AudioSource
}

struct RecordingChunk: Sendable {
    var fileURL: URL
    var startedAt: Date
}

struct LiveBriefError: LocalizedError {
    var message: String

    var errorDescription: String? { message }
}
