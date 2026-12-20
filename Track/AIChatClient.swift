import Foundation

struct AIToolCall: Equatable {
    var id: String
    var name: String
    var arguments: String
}

struct AIChatTurn {
    var text: String
    var toolCalls: [AIToolCall]
    var assistantPayload: [String: Any]
}

enum AIChatClient {
    static let tools: [[String: Any]] = [
        tool("get_plan", "Read the current training plan summary and this week's sessions.", [:]),
        tool("get_day", "Read every planned session on one date.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date"]),
        tool("update_session", "Edit one session on a date. Omit fields that should stay the same.", [
            "date": ["type": "string"],
            "title": ["type": "string"],
            "kind": ["type": "string", "description": "run, gym, hybrid, recovery, or rest"],
            "durationMinutes": ["type": "integer"],
            "distanceKm": ["type": "number"],
            "pace": ["type": "string"],
            "intensity": ["type": "string"],
            "purpose": ["type": "string"],
            "why": ["type": "string"],
            "warmup": ["type": "string"],
            "cooldown": ["type": "string"],
        ], required: ["date"]),
        tool("move_session", "Move the session on one date to another date.", [
            "fromDate": ["type": "string"],
            "toDate": ["type": "string"],
        ], required: ["fromDate", "toDate"]),
        tool("set_rest_day", "Turn a date into a rest day.", [
            "date": ["type": "string"],
        ], required: ["date"]),
        tool("list_calendar_day", "Read calendar tasks on one date.", [
            "date": ["type": "string"],
        ], required: ["date"]),
        tool("open_calendar", "Open the calendar screen.", [:]),
        tool("generate_plan", "Generate a new day-by-day training plan from the athlete profile.", [:]),
    ]

    static func turn(
        settings: AISettingsStore,
        system: String,
        messages: [[String: Any]]
    ) async throws -> AIChatTurn {
        let key = settings.apiKey
        guard !key.isEmpty else { throw AIClientError.missingKey }
        let model = settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? settings.provider.defaultModel
            : settings.model

        if settings.provider == .anthropic {
            return try await anthropic(key: key, model: model, system: system, messages: messages)
        }
        return try await chatCompletions(
            provider: settings.provider,
            key: key,
            model: model,
            system: system,
            messages: messages
        )
    }

    private static func chatCompletions(
        provider: AIProvider,
        key: String,
        model: String,
        system: String,
        messages: [[String: Any]]
    ) async throws -> AIChatTurn {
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

        var payloadMessages: [[String: Any]] = [["role": "system", "content": system]]
        payloadMessages.append(contentsOf: messages)
        var body: [String: Any] = [
            "model": model,
            "tools": tools.map { item in
                [
                    "type": "function",
                    "function": item,
                ]
            },
            "messages": payloadMessages,
        ]
        if provider == .openai {
            body["max_completion_tokens"] = 8000
        } else {
            body["max_tokens"] = 8000
        }
        let lowered = model.lowercased()
        if !(lowered.contains("o1") || lowered.contains("o3") || lowered.contains("o4") || lowered.contains("gpt-5") || lowered.contains("reason")) {
            body["temperature"] = 0.3
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await AIHTTP.session.data(for: request)
        } catch {
            throw AIHTTP.map(error)
        }
        try throwIfNeeded(data: data, response: response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any] else {
            throw AIClientError.badResponse
        }

        let text: String
        if let value = message["content"] as? String {
            text = value
        } else if let parts = message["content"] as? [[String: Any]] {
            text = parts.compactMap { $0["text"] as? String }.joined()
        } else {
            text = ""
        }
        let calls = parseToolCalls(from: message)
        return AIChatTurn(text: text, toolCalls: calls, assistantPayload: normalizedAssistantPayload(message, calls: calls))
    }

    private static func anthropic(
        key: String,
        model: String,
        system: String,
        messages: [[String: Any]]
    ) async throws -> AIChatTurn {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 600
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(key, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        let anthropicTools = tools.map { item -> [String: Any] in
            [
                "name": item["name"] as? String ?? "",
                "description": item["description"] as? String ?? "",
                "input_schema": item["parameters"] as? [String: Any] ?? ["type": "object", "properties": [:]],
            ]
        }
        let body: [String: Any] = [
            "model": model,
            "max_tokens": 8000,
            "temperature": 0.3,
            "system": system,
            "tools": anthropicTools,
            "messages": messages,
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await AIHTTP.session.data(for: request)
        } catch {
            throw AIHTTP.map(error)
        }
        try throwIfNeeded(data: data, response: response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = json["content"] as? [[String: Any]] else {
            throw AIClientError.badResponse
        }

        let text = content.compactMap { block -> String? in
            guard block["type"] as? String == "text" else { return nil }
            return block["text"] as? String
        }.joined(separator: "\n")

        let calls = content.compactMap { block -> AIToolCall? in
            guard block["type"] as? String == "tool_use",
                  let id = block["id"] as? String,
                  let name = block["name"] as? String else { return nil }
            let input = block["input"] ?? [:]
            let arguments = (try? JSONSerialization.data(withJSONObject: input)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
            return AIToolCall(id: id, name: name, arguments: arguments)
        }

        return AIChatTurn(
            text: text,
            toolCalls: calls,
            assistantPayload: ["role": "assistant", "content": content]
        )
    }

    private static func tool(
        _ name: String,
        _ description: String,
        _ properties: [String: Any],
        required: [String] = []
    ) -> [String: Any] {
        [
            "name": name,
            "description": description,
            "parameters": [
                "type": "object",
                "properties": properties,
                "required": required,
            ],
        ]
    }

    static func parseToolCalls(from message: [String: Any]) -> [AIToolCall] {
        var calls = (message["tool_calls"] as? [[String: Any]] ?? []).compactMap { call -> AIToolCall? in
            let function = call["function"] as? [String: Any] ?? call
            guard let name = function["name"] as? String, !name.isEmpty else { return nil }
            let id = (call["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
            return AIToolCall(id: id, name: name, arguments: argumentString(function["arguments"] ?? call["arguments"]))
        }
        if calls.isEmpty, let function = message["function_call"] as? [String: Any], let name = function["name"] as? String {
            calls = [AIToolCall(id: "call_legacy", name: name, arguments: argumentString(function["arguments"]))]
        }
        return calls
    }

    static func argumentString(_ value: Any?) -> String {
        if let text = value as? String, !text.isEmpty { return text }
        if let object = value as? [String: Any],
           let data = try? JSONSerialization.data(withJSONObject: object),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return "{}"
    }

    static func normalizedAssistantPayload(_ message: [String: Any], calls: [AIToolCall]) -> [String: Any] {
        var payload = message
        payload["role"] = "assistant"
        if payload["content"] == nil || payload["content"] is NSNull {
            payload["content"] = calls.isEmpty ? "" : NSNull()
        }
        if !calls.isEmpty {
            payload["tool_calls"] = calls.map { call in
                [
                    "id": call.id,
                    "type": "function",
                    "function": [
                        "name": call.name,
                        "arguments": call.arguments,
                    ],
                ]
            }
        }
        payload.removeValue(forKey: "refusal")
        payload.removeValue(forKey: "annotations")
        payload.removeValue(forKey: "audio")
        return payload
    }

    private static func throwIfNeeded(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw AIClientError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8) ?? "Request failed (\(http.statusCode))."
            throw AIClientError.server(message)
        }
    }
}
