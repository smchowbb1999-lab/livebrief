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

    var title: String { rawValue }
}

struct AppSettings: Codable, Equatable {
    var transcriptModel = "gemini-3-flash-lite"
    var summaryProvider = SummaryProvider.deepSeek
    var summaryModel = SummaryProvider.deepSeek.defaultModel
    var outputLanguage = OutputLanguage.traditionalChinese
    var chunkSeconds = 30
    var summaryEvery = 2
}

struct TranscriptSegment: Identifiable, Codable, Equatable {
    var id = UUID()
    var number: Int
    var startedAt: Date
    var text: String

    var timeLabel: String {
        Self.timeFormatter.string(from: startedAt)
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

    static func empty(sourceName: String = "Microphone recording") -> Brief {
        Brief(
            title: "LiveBrief",
            sourceName: sourceName,
            createdAt: Date(),
            updatedAt: Date(),
            summary: "",
            transcript: []
        )
    }

    var markdown: String {
        let transcriptText = transcript
            .map { "[\($0.timeLabel)] \($0.text)" }
            .joined(separator: "\n\n")

        return [
            "# \(title)",
            "",
            "Source: \(sourceName)",
            "Created: \(Self.dateFormatter.string(from: createdAt))",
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
    case error

    var title: String {
        switch self {
        case .idle:
            return "Idle"
        case .recording:
            return "Live"
        case .processing:
            return "Processing"
        case .stopped:
            return "Stopped"
        case .needsKey:
            return "Needs key"
        case .error:
            return "Error"
        }
    }

    var systemImage: String {
        switch self {
        case .idle:
            return "pause.circle"
        case .recording:
            return "waveform.circle.fill"
        case .processing:
            return "arrow.triangle.2.circlepath.circle"
        case .stopped:
            return "checkmark.circle"
        case .needsKey:
            return "key.horizontal"
        case .error:
            return "exclamationmark.triangle"
        }
    }
}

struct LiveBriefError: LocalizedError {
    var message: String

    var errorDescription: String? { message }
}
