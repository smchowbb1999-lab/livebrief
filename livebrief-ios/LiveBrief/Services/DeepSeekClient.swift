import Foundation

struct DeepSeekClient {
    var apiKey: String
    var model: String

    func summarize(prompt: String) async throws -> String {
        guard let url = URL(string: "https://api.deepseek.com/chat/completions") else {
            throw LiveBriefError(message: "The DeepSeek endpoint is not valid.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(DeepSeekChatRequest(
            model: model,
            messages: [
                DeepSeekMessage(role: "system", content: "You summarize livestream and recording transcripts accurately and concisely. Do not invent facts."),
                DeepSeekMessage(role: "user", content: prompt)
            ],
            temperature: 0.2
        ))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse else {
            throw LiveBriefError(message: "DeepSeek returned an invalid response.")
        }

        guard (200..<300).contains(httpResponse.statusCode) else {
            throw LiveBriefError(message: Self.errorMessage(from: data, fallback: "DeepSeek request failed with HTTP \(httpResponse.statusCode)."))
        }

        let decoded = try JSONDecoder().decode(DeepSeekChatResponse.self, from: data)
        return decoded.choices.first?.message.content.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    private static func errorMessage(from data: Data, fallback: String) -> String {
        if let apiError = try? JSONDecoder().decode(DeepSeekAPIError.self, from: data) {
            return apiError.error.message
        }
        return fallback
    }
}

private struct DeepSeekChatRequest: Encodable {
    var model: String
    var messages: [DeepSeekMessage]
    var temperature: Double
}

private struct DeepSeekMessage: Codable {
    var role: String
    var content: String
}

private struct DeepSeekChatResponse: Decodable {
    var choices: [DeepSeekChoice]
}

private struct DeepSeekChoice: Decodable {
    var message: DeepSeekMessage
}

private struct DeepSeekAPIError: Decodable {
    var error: DeepSeekAPIErrorBody
}

private struct DeepSeekAPIErrorBody: Decodable {
    var message: String
}
