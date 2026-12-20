import Foundation

enum AIClientError: LocalizedError {
    case missingKey
    case badResponse
    case server(String)
    case timedOut

    var errorDescription: String? {
        switch self {
        case .missingKey: "Add an API key in Settings first."
        case .badResponse: "The model returned a plan that could not be read."
        case .server(let message): message
        case .timedOut: "The model took too long to answer. Keep Track open and try again."
        }
    }
}

enum AIHTTP {
    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 600
        config.timeoutIntervalForResource = 900
        config.waitsForConnectivity = true
        return URLSession(configuration: config)
    }()

    static func map(_ error: Error) -> Error {
        if let urlError = error as? URLError, urlError.code == .timedOut {
            return AIClientError.timedOut
        }
        return error
    }
}

enum AIClient {
    static func complete(settings: AISettingsStore, system: String, user: String, maxTokens: Int = 4000) async throws -> String {
        let key = settings.apiKey
        guard !key.isEmpty else { throw AIClientError.missingKey }
        let model = settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? settings.provider.defaultModel
            : settings.model

        do {
            switch settings.provider {
            case .anthropic:
                return try await anthropic(key: key, model: model, system: system, user: user, maxTokens: maxTokens)
            case .openai, .openrouter, .xai:
                return try await chatCompletions(
                    provider: settings.provider,
                    key: key,
                    model: model,
                    system: system,
                    user: user,
                    maxTokens: maxTokens
                )
            }
        } catch {
            throw AIHTTP.map(error)
        }
    }

    private static func chatCompletions(
        provider: AIProvider,
        key: String,
        model: String,
        system: String,
        user: String,
        maxTokens: Int
    ) async throws -> String {
        let url: URL
        switch provider {
        case .openai: url = URL(string: "https://api.openai.com/v1/chat/completions")!
        case .openrouter: url = URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .xai: url = URL(string: "https://api.x.ai/v1/chat/completions")!
        case .anthropic: url = URL(string: "https://api.openai.com/v1/chat/completions")!
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if provider == .openrouter {
            request.setValue("https://github.com/iamadityaanjana/track", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("Track", forHTTPHeaderField: "X-Title")
        }

        func send(jsonMode: Bool, stream: Bool) async throws -> String {
            var body: [String: Any] = [
                "model": model,
                "stream": stream,
                "messages": [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user],
                ],
            ]
            if !omitsTemperature(model) {
                body["temperature"] = 0.4
            }
            if provider == .openai || usesCompletionTokens(model) {
                body["max_completion_tokens"] = maxTokens
            } else {
                body["max_tokens"] = maxTokens
            }
            if jsonMode {
                body["response_format"] = ["type": "json_object"]
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            if stream {
                return try await streamChatText(request)
            }
            let (data, response) = try await AIHTTP.session.data(for: request)
            try throwIfNeeded(data: data, response: response)
            return try messageText(from: data)
        }

        do {
            return try await send(jsonMode: true, stream: true)
        } catch let error as AIClientError {
            if case .server(let message) = error, shouldRetryWithoutJSONMode(message) {
                do {
                    return try await send(jsonMode: false, stream: true)
                } catch {
                    return try await send(jsonMode: false, stream: false)
                }
            }
            if case .badResponse = error {
                return try await send(jsonMode: true, stream: false)
            }
            throw error
        }
    }

    private static func anthropic(key: String, model: String, system: String, user: String, maxTokens: Int) async throws -> String {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        func send(stream: Bool) async throws -> String {
            var body: [String: Any] = [
                "model": model,
                "max_tokens": maxTokens,
                "stream": stream,
                "system": system,
                "messages": [
                    ["role": "user", "content": user],
                ],
            ]
            if !omitsTemperature(model) {
                body["temperature"] = 0.4
            }
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            if stream {
                return try await streamAnthropicText(request)
            }
            let (data, response) = try await AIHTTP.session.data(for: request)
            try throwIfNeeded(data: data, response: response)
            let decoded = try JSONDecoder().decode(AnthropicResponse.self, from: data)
            let text = decoded.content.compactMap { $0.type == "text" ? $0.text : nil }.joined()
            guard !text.isEmpty else { throw AIClientError.badResponse }
            return text
        }

        do {
            return try await send(stream: true)
        } catch let error as AIClientError {
            if case .badResponse = error {
                return try await send(stream: false)
            }
            throw error
        }
    }

    private static func throwIfNeeded(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw AIClientError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Request failed (\(http.statusCode))."
            throw AIClientError.server(message)
        }
    }
}

private func omitsTemperature(_ model: String) -> Bool {
    let name = model.lowercased()
    return name.contains("o1") || name.contains("o3") || name.contains("o4") || name.contains("gpt-5") || name.contains("reason")
}

private func usesCompletionTokens(_ model: String) -> Bool {
    let name = model.lowercased()
    return name.contains("gpt-5") || name.contains("o1") || name.contains("o3") || name.contains("o4")
}

private func shouldRetryWithoutJSONMode(_ message: String) -> Bool {
    let text = message.lowercased()
    return text.contains("response_format") || text.contains("json_object") || text.contains("json mode") || text.contains("json_schema")
}

private func streamChatText(_ request: URLRequest) async throws -> String {
    let (bytes, response) = try await AIHTTP.session.bytes(for: request)
    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
        var data = Data()
        for try await byte in bytes { data.append(byte) }
        let message = String(data: data, encoding: .utf8) ?? "Request failed (\(http.statusCode))."
        throw AIClientError.server(message)
    }

    var text = ""
    for try await line in bytes.lines {
        guard line.hasPrefix("data:") else { continue }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { break }
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
            throw AIClientError.server(message)
        }
        guard let choices = json["choices"] as? [[String: Any]], let choice = choices.first else { continue }
        if let delta = choice["delta"] as? [String: Any] {
            text += textPiece(from: delta["content"])
        }
        if text.isEmpty, let message = choice["message"] as? [String: Any] {
            text += textPiece(from: message["content"])
        }
    }
    guard !text.isEmpty else { throw AIClientError.badResponse }
    return text
}

private func streamAnthropicText(_ request: URLRequest) async throws -> String {
    let (bytes, response) = try await AIHTTP.session.bytes(for: request)
    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
        var data = Data()
        for try await byte in bytes { data.append(byte) }
        let message = String(data: data, encoding: .utf8) ?? "Request failed (\(http.statusCode))."
        throw AIClientError.server(message)
    }

    var text = ""
    for try await line in bytes.lines {
        guard line.hasPrefix("data:") else { continue }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        guard let data = payload.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
        if json["type"] as? String == "error" {
            let message = (json["error"] as? [String: Any])?["message"] as? String ?? "Anthropic request failed."
            throw AIClientError.server(message)
        }
        if json["type"] as? String == "content_block_delta",
           let delta = json["delta"] as? [String: Any],
           let piece = delta["text"] as? String {
            text += piece
        }
    }
    guard !text.isEmpty else { throw AIClientError.badResponse }
    return text
}

private func textPiece(from value: Any?) -> String {
    if let text = value as? String { return text }
    if let parts = value as? [[String: Any]] {
        return parts.compactMap { $0["text"] as? String }.joined()
    }
    return ""
}

private func messageText(from data: Data) throws -> String {
    guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
          let choices = json["choices"] as? [[String: Any]],
          let message = choices.first?["message"] as? [String: Any] else {
        throw AIClientError.badResponse
    }
    let text = textPiece(from: message["content"])
    if !text.isEmpty { return text }
    throw AIClientError.badResponse
}

private struct AnthropicResponse: Decodable {
    struct Block: Decodable {
        var type: String
        var text: String?
    }
    var content: [Block]
}
