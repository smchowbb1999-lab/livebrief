import Foundation

struct GeminiClient {
    var apiKey: String
    var model: String

    func transcribeAudio(fileURL: URL, mimeType: String, outputLanguage: OutputLanguage) async throws -> String {
        let audioData = try Data(contentsOf: fileURL)
        let base64Audio = audioData.base64EncodedString()
        let prompt = [
            "Transcribe this audio chunk.",
            "Return only the spoken words, with no markdown and no explanation.",
            "The speech may include Cantonese, Mandarin, English, public figures, politics, meetings, lectures, podcasts, and place names.",
            outputLanguage == .english
                ? "Keep the transcript in the original spoken language unless the audio is English."
                : "Use Traditional Chinese characters for Chinese speech when possible."
        ].joined(separator: " ")

        let response = try await generateContent(parts: [
            .textPart(prompt),
            .inlineDataPart(mimeType: mimeType, data: base64Audio)
        ], temperature: 0.1)

        return response.extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func summarize(prompt: String) async throws -> String {
        let response = try await generateContent(parts: [.textPart(prompt)], temperature: 0.2)
        return response.extractedText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func generateContent(parts: [GeminiPart], temperature: Double) async throws -> GeminiGenerateContentResponse {
        guard let encodedModel = model.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(encodedModel):generateContent") else {
            throw LiveBriefError(message: "The Gemini model name is not valid.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONEncoder().encode(GeminiGenerateContentRequest(
            contents: [
                GeminiContent(role: "user", parts: parts)
            ],
            generationConfig: GeminiGenerationConfig(temperature: temperature)
        ))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LiveBriefError(message: "Gemini returned an invalid response.")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw LiveBriefError(message: Self.errorMessage(from: data, fallback: "Gemini request failed with HTTP \(httpResponse.statusCode)."))
        }

        return try JSONDecoder().decode(GeminiGenerateContentResponse.self, from: data)
    }

    private static func errorMessage(from data: Data, fallback: String) -> String {
        if let apiError = try? JSONDecoder().decode(GeminiAPIError.self, from: data) {
            return apiError.error.message
        }
        return fallback
    }
}

private struct GeminiGenerateContentRequest: Encodable {
    var contents: [GeminiContent]
    var generationConfig: GeminiGenerationConfig
}

private struct GeminiContent: Codable {
    var role: String?
    var parts: [GeminiPart]
}

private struct GeminiPart: Codable {
    var text: String?
    var inlineData: GeminiInlineData?

    enum CodingKeys: String, CodingKey {
        case text
        case inlineData = "inline_data"
    }

    static func textPart(_ value: String) -> GeminiPart {
        GeminiPart(text: value, inlineData: nil)
    }

    static func inlineDataPart(mimeType: String, data: String) -> GeminiPart {
        GeminiPart(text: nil, inlineData: GeminiInlineData(mimeType: mimeType, data: data))
    }
}

private struct GeminiInlineData: Codable {
    var mimeType: String
    var data: String

    enum CodingKeys: String, CodingKey {
        case mimeType = "mime_type"
        case data
    }
}

private struct GeminiGenerationConfig: Codable {
    var temperature: Double
}

private struct GeminiGenerateContentResponse: Decodable {
    var candidates: [GeminiCandidate]?

    var extractedText: String {
        candidates?.first?.content.parts.compactMap(\.text).joined(separator: "\n") ?? ""
    }
}

private struct GeminiCandidate: Decodable {
    var content: GeminiContent
}

private struct GeminiAPIError: Decodable {
    var error: GeminiAPIErrorBody
}

private struct GeminiAPIErrorBody: Decodable {
    var message: String
}
