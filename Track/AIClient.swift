import Foundation

enum AIClientError: LocalizedError {
    case missingKey
    case badResponse
    case server(String)
    case timedOut
    case thinkingOnly

    var errorDescription: String? {
        switch self {
        case .missingKey: "Add an API key in Settings first."
        case .badResponse: "The model returned a reply that could not be read."
        case .server(let message): message
        case .timedOut: "The model took too long to answer. Keep Track open and try again."
        case .thinkingOnly: "The model spent its reply thinking and sent no answer. Try again, or pick a faster model in Settings."
        }
    }
}

enum AIStreamEvent {
    case thinking(String)
    case text(String)
}

enum AILog {
    static func debug(_ message: @autoclosure () -> String) {
        #if DEBUG
        print("[AI] \(message())")
        #endif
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

    static func errorMessage(_ data: Data, status: Int) -> String {
        if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = json["error"] as? [String: Any] {
                var message = error["message"] as? String ?? "Request failed"
                if let raw = (error["metadata"] as? [String: Any])?["raw"] as? String {
                    message += " · \(raw)"
                }
                return "\(message) (\(status))"
            }
            if let message = json["error"] as? String { return "\(message) (\(status))" }
            if let message = json["message"] as? String { return "\(message) (\(status))" }
        }
        let text = String(data: data, encoding: .utf8) ?? ""
        return text.isEmpty ? "Request failed (\(status))." : "\(text) (\(status))"
    }

    static func endpoint(for provider: AIProvider) -> URL {
        switch provider {
        case .openai: URL(string: "https://api.openai.com/v1/chat/completions")!
        case .openrouter: URL(string: "https://openrouter.ai/api/v1/chat/completions")!
        case .xai: URL(string: "https://api.x.ai/v1/chat/completions")!
        case .anthropic: URL(string: "https://api.anthropic.com/v1/messages")!
        }
    }

    static func request(provider: AIProvider, key: String) -> URLRequest {
        var request = URLRequest(url: endpoint(for: provider))
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        switch provider {
        case .anthropic:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openai, .openrouter, .xai:
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        if provider == .openrouter {
            request.setValue("https://github.com/iamadityaanjana/track", forHTTPHeaderField: "HTTP-Referer")
            request.setValue("Track", forHTTPHeaderField: "X-Title")
        }
        return request
    }
}

struct AIRequestOptions {
    var maxTokens: Int
    var jsonMode = false
    var reasoning = true
    var temperature: Double? = 0.4
    var stream = true
}

enum AIAdaptive {
    static func run<T>(_ options: AIRequestOptions, _ send: (AIRequestOptions) async throws -> T) async throws -> T {
        var current = options
        for _ in 0..<5 {
            do {
                return try await send(current)
            } catch AIClientError.server(let message) {
                guard let next = adjust(current, for: message) else { throw AIClientError.server(message) }
                AILog.debug("retrying after: \(message.prefix(200))")
                current = next
            } catch {
                throw AIHTTP.map(error)
            }
        }
        return try await send(current)
    }

    private static func adjust(_ options: AIRequestOptions, for message: String) -> AIRequestOptions? {
        let text = message.lowercased()
        var next = options
        if next.jsonMode, text.contains("response_format") || text.contains("json_object") || text.contains("json mode") {
            next.jsonMode = false
            return next
        }
        if next.reasoning, text.contains("reasoning") {
            next.reasoning = false
            return next
        }
        if next.temperature != nil, text.contains("temperature") {
            next.temperature = nil
            return next
        }
        let tokenLimit = text.contains("max_tokens") || text.contains("max_completion_tokens")
            || text.contains("too large") || text.contains("maximum") || text.contains("output tokens")
        if tokenLimit, next.maxTokens > 16000 {
            next.maxTokens = 16000
            return next
        }
        if tokenLimit, next.maxTokens > 8000 {
            next.maxTokens = 8000
            return next
        }
        if next.stream, text.contains("stream") {
            next.stream = false
            return next
        }
        return nil
    }
}

enum AIModel {
    static func resolved(_ settings: AISettingsStore) -> String {
        let model = settings.model.trimmingCharacters(in: .whitespacesAndNewlines)
        return model.isEmpty ? settings.provider.defaultModel : model
    }

    static func isReasoning(_ model: String) -> Bool {
        let base = (model.split(separator: "/").last.map(String.init) ?? model).lowercased()
        return base.hasPrefix("o1") || base.hasPrefix("o3") || base.hasPrefix("o4")
            || base.contains("gpt-5") || base.contains("reason") || base.contains("thinking")
            || base.contains("-r1") || base.hasPrefix("r1")
    }

    static func chatBody(
        provider: AIProvider,
        model: String,
        messages: [[String: Any]],
        tools: [[String: Any]]?,
        options: AIRequestOptions
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "messages": messages,
        ]
        if options.stream { body["stream"] = true }
        if let tools, !tools.isEmpty { body["tools"] = tools }
        if provider == .openai {
            body["max_completion_tokens"] = options.maxTokens
        } else {
            body["max_tokens"] = options.maxTokens
        }
        if let temperature = options.temperature, !isReasoning(model) {
            body["temperature"] = temperature
        }
        if options.jsonMode {
            body["response_format"] = ["type": "json_object"]
        }
        if options.reasoning {
            switch provider {
            case .openai:
                if isReasoning(model) { body["reasoning_effort"] = "low" }
            case .openrouter:
                body["reasoning"] = ["effort": "low"]
            case .xai:
                if model.lowercased().contains("mini") { body["reasoning_effort"] = "low" }
            case .anthropic:
                break
            }
        }
        return body
    }

    static func anthropicBody(
        model: String,
        system: String,
        messages: [[String: Any]],
        tools: [[String: Any]]?,
        options: AIRequestOptions
    ) -> [String: Any] {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": options.maxTokens,
            "system": system,
            "messages": messages,
        ]
        if options.stream { body["stream"] = true }
        if let tools, !tools.isEmpty { body["tools"] = tools }
        if let temperature = options.temperature { body["temperature"] = temperature }
        return body
    }
}

struct ChatStreamResult {
    struct PartialCall {
        var id = ""
        var name = ""
        var arguments = ""
    }

    var text = ""
    var reasoning = ""
    var calls: [Int: PartialCall] = [:]

    var toolCalls: [AIToolCall] {
        calls.keys.sorted().compactMap { index in
            guard let call = calls[index], !call.name.isEmpty else { return nil }
            let id = call.id.isEmpty ? "call_\(index)_\(UUID().uuidString.prefix(8))" : call.id
            return AIToolCall(id: id, name: call.name, arguments: call.arguments.isEmpty ? "{}" : call.arguments)
        }
    }
}

enum AIStream {
    static func chat(_ request: URLRequest, onEvent: ((AIStreamEvent) -> Void)?) async throws -> ChatStreamResult {
        let (bytes, response) = try await AIHTTP.session.bytes(for: request)
        try await throwIfFailed(bytes: bytes, response: response)

        var result = ChatStreamResult()
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            if let error = json["error"] as? [String: Any] {
                throw AIClientError.server(error["message"] as? String ?? "The model stream failed.")
            }
            guard let choice = (json["choices"] as? [[String: Any]])?.first else { continue }
            let delta = choice["delta"] as? [String: Any] ?? choice["message"] as? [String: Any] ?? [:]

            for key in ["reasoning", "reasoning_content"] {
                if let piece = delta[key] as? String, !piece.isEmpty {
                    result.reasoning += piece
                    onEvent?(.thinking(piece))
                }
            }
            let piece = textPiece(delta["content"])
            if !piece.isEmpty {
                result.text += piece
                onEvent?(.text(piece))
            }
            for (offset, call) in (delta["tool_calls"] as? [[String: Any]] ?? []).enumerated() {
                let index = call["index"] as? Int ?? offset
                var partial = result.calls[index] ?? ChatStreamResult.PartialCall()
                if let id = call["id"] as? String, !id.isEmpty { partial.id = id }
                let function = call["function"] as? [String: Any] ?? [:]
                if let name = function["name"] as? String, !name.isEmpty { partial.name = name }
                if let arguments = function["arguments"] as? String {
                    partial.arguments += arguments
                } else if let object = function["arguments"] as? [String: Any],
                          let data = try? JSONSerialization.data(withJSONObject: object),
                          let text = String(data: data, encoding: .utf8) {
                    partial.arguments = text
                }
                result.calls[index] = partial
            }
        }
        AILog.debug("stream done · text \(result.text.count) chars · thinking \(result.reasoning.count) chars · tools \(result.calls.count)")
        return result
    }

    static func chatOnce(_ request: URLRequest) async throws -> ChatStreamResult {
        let (data, response) = try await AIHTTP.session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AIClientError.server(AIHTTP.errorMessage(data, status: http.statusCode))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let message = (json["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any] else {
            throw AIClientError.badResponse
        }
        var result = ChatStreamResult()
        result.text = textPiece(message["content"])
        result.reasoning = (message["reasoning"] as? String) ?? (message["reasoning_content"] as? String) ?? ""
        for (index, call) in (message["tool_calls"] as? [[String: Any]] ?? []).enumerated() {
            let function = call["function"] as? [String: Any] ?? [:]
            result.calls[index] = ChatStreamResult.PartialCall(
                id: call["id"] as? String ?? "",
                name: function["name"] as? String ?? "",
                arguments: AIChatClient.argumentString(function["arguments"])
            )
        }
        return result
    }

    static func anthropic(_ request: URLRequest, onEvent: ((AIStreamEvent) -> Void)?) async throws -> [[String: Any]] {
        let (bytes, response) = try await AIHTTP.session.bytes(for: request)
        try await throwIfFailed(bytes: bytes, response: response)

        var blocks: [Int: [String: Any]] = [:]
        var partialJSON: [Int: String] = [:]
        for try await line in bytes.lines {
            guard line.hasPrefix("data:") else { continue }
            let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
            let index = json["index"] as? Int ?? 0
            switch json["type"] as? String {
            case "error":
                let message = (json["error"] as? [String: Any])?["message"] as? String ?? "Anthropic request failed."
                throw AIClientError.server(message)
            case "content_block_start":
                blocks[index] = json["content_block"] as? [String: Any] ?? [:]
            case "content_block_delta":
                guard let delta = json["delta"] as? [String: Any] else { continue }
                switch delta["type"] as? String {
                case "text_delta":
                    let piece = delta["text"] as? String ?? ""
                    var block = blocks[index] ?? ["type": "text", "text": ""]
                    block["text"] = (block["text"] as? String ?? "") + piece
                    blocks[index] = block
                    onEvent?(.text(piece))
                case "thinking_delta":
                    onEvent?(.thinking(delta["thinking"] as? String ?? ""))
                case "input_json_delta":
                    partialJSON[index, default: ""] += delta["partial_json"] as? String ?? ""
                default:
                    break
                }
            default:
                break
            }
        }

        return blocks.keys.sorted().compactMap { index -> [String: Any]? in
            guard var block = blocks[index] else { return nil }
            switch block["type"] as? String {
            case "text":
                return block
            case "tool_use":
                let raw = partialJSON[index] ?? ""
                let input = raw.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any] ?? [:]
                block["input"] = input
                return block
            default:
                return nil
            }
        }
    }

    static func anthropicOnce(_ request: URLRequest) async throws -> [[String: Any]] {
        let (data, response) = try await AIHTTP.session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw AIClientError.server(AIHTTP.errorMessage(data, status: http.statusCode))
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw AIClientError.badResponse
        }
        return content.filter { ["text", "tool_use"].contains($0["type"] as? String ?? "") }
    }

    private static func throwIfFailed(bytes: URLSession.AsyncBytes, response: URLResponse) async throws {
        guard let http = response as? HTTPURLResponse else { throw AIClientError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            var data = Data()
            for try await byte in bytes { data.append(byte) }
            let message = AIHTTP.errorMessage(data, status: http.statusCode)
            AILog.debug("HTTP \(http.statusCode): \(message.prefix(300))")
            throw AIClientError.server(message)
        }
    }

    static func textPiece(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let parts = value as? [[String: Any]] {
            return parts.compactMap { $0["text"] as? String }.joined()
        }
        return ""
    }
}

enum AIClient {
    static func complete(
        settings: AISettingsStore,
        system: String,
        user: String,
        maxTokens: Int = 4000,
        onEvent: ((AIStreamEvent) -> Void)? = nil
    ) async throws -> String {
        let key = settings.apiKey
        guard !key.isEmpty else { throw AIClientError.missingKey }
        let provider = settings.provider
        let model = AIModel.resolved(settings)
        AILog.debug("complete · \(provider.rawValue) · \(model) · max \(maxTokens)")

        let initial = AIRequestOptions(maxTokens: maxTokens, jsonMode: provider != .anthropic)
        return try await AIAdaptive.run(initial) { options in
            var request = AIHTTP.request(provider: provider, key: key)
            if provider == .anthropic {
                let body = AIModel.anthropicBody(
                    model: model,
                    system: system,
                    messages: [["role": "user", "content": user]],
                    tools: nil,
                    options: options
                )
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
                let blocks = options.stream
                    ? try await AIStream.anthropic(request, onEvent: onEvent)
                    : try await AIStream.anthropicOnce(request)
                let text = blocks.compactMap { $0["text"] as? String }.joined()
                guard !text.isEmpty else { throw AIClientError.badResponse }
                return text
            }

            let body = AIModel.chatBody(
                provider: provider,
                model: model,
                messages: [
                    ["role": "system", "content": system],
                    ["role": "user", "content": user],
                ],
                tools: nil,
                options: options
            )
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let result = options.stream
                ? try await AIStream.chat(request, onEvent: onEvent)
                : try await AIStream.chatOnce(request)
            if result.text.isEmpty {
                throw result.reasoning.isEmpty ? AIClientError.badResponse : AIClientError.thinkingOnly
            }
            return result.text
        }
    }
}
