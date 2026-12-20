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
        tool("get_plan", "Read the current training plan summary and the next two weeks.", [:]),
        tool("get_day", "Read every planned session on one date.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date"]),
        tool("update_session", "Edit one session on a date. A day can have a run and a gym session; target one with match_kind. Send only the fields that change.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "match_kind": ["type": "string", "description": "Which session to edit when the day has several: run, gym, recovery, or rest"],
            "title": ["type": "string"],
            "kind": ["type": "string", "description": "New kind: run, gym, hybrid, recovery, or rest"],
            "durationMinutes": ["type": "integer"],
            "distanceKm": ["type": "number"],
            "pace": ["type": "string"],
            "intensity": ["type": "string"],
            "purpose": ["type": "string"],
            "why": ["type": "string"],
            "warmup": ["type": "string"],
            "cooldown": ["type": "string"],
        ], required: ["date"]),
        tool("move_session", "Move sessions from one date to another. Without kind, the whole day swaps with the target day. With kind, only that session moves and joins the target day.", [
            "fromDate": ["type": "string", "description": "YYYY-MM-DD"],
            "toDate": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "Optional: run, gym, recovery"],
        ], required: ["fromDate", "toDate"]),
        tool("add_session", "Add a session to a date, for example a light gym session after a run.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
            "title": ["type": "string"],
            "durationMinutes": ["type": "integer"],
            "distanceKm": ["type": "number"],
            "pace": ["type": "string"],
            "intensity": ["type": "string"],
            "purpose": ["type": "string"],
            "why": ["type": "string"],
        ], required: ["date", "kind", "title"]),
        tool("remove_session", "Remove one session from a date. The day becomes rest if nothing is left.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
        ], required: ["date"]),
        tool("set_rest_day", "Turn a whole date into a rest day.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date"]),
        tool("list_calendar_day", "Read calendar tasks on one date.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date"]),
        tool("open_calendar", "Open the calendar screen.", [:]),
        tool("generate_plan", "Generate a new day-by-day training plan from the athlete profile. Runs in the background.", [:]),
    ]

    static func turn(
        settings: AISettingsStore,
        system: String,
        messages: [[String: Any]],
        onEvent: ((AIStreamEvent) -> Void)? = nil
    ) async throws -> AIChatTurn {
        let key = settings.apiKey
        guard !key.isEmpty else { throw AIClientError.missingKey }
        let provider = settings.provider
        let model = AIModel.resolved(settings)
        AILog.debug("chat turn · \(provider.rawValue) · \(model) · \(messages.count) messages")

        let initial = AIRequestOptions(maxTokens: 8000, temperature: 0.3)
        return try await AIAdaptive.run(initial) { options in
            var request = AIHTTP.request(provider: provider, key: key)
            if provider == .anthropic {
                let body = AIModel.anthropicBody(
                    model: model,
                    system: system,
                    messages: messages,
                    tools: anthropicTools,
                    options: options
                )
                request.httpBody = try JSONSerialization.data(withJSONObject: body)
                let content = options.stream
                    ? try await AIStream.anthropic(request, onEvent: onEvent)
                    : try await AIStream.anthropicOnce(request)
                return anthropicTurn(content)
            }

            var payload: [[String: Any]] = [["role": "system", "content": system]]
            payload.append(contentsOf: messages)
            let body = AIModel.chatBody(
                provider: provider,
                model: model,
                messages: payload,
                tools: tools.map { ["type": "function", "function": $0] },
                options: options
            )
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            let result = options.stream
                ? try await AIStream.chat(request, onEvent: onEvent)
                : try await AIStream.chatOnce(request)
            let calls = result.toolCalls
            if result.text.isEmpty, calls.isEmpty, !result.reasoning.isEmpty {
                throw AIClientError.thinkingOnly
            }
            return AIChatTurn(
                text: result.text,
                toolCalls: calls,
                assistantPayload: assistantPayload(text: result.text, calls: calls)
            )
        }
    }

    private static var anthropicTools: [[String: Any]] {
        tools.map { item in
            [
                "name": item["name"] as? String ?? "",
                "description": item["description"] as? String ?? "",
                "input_schema": item["parameters"] as? [String: Any] ?? ["type": "object", "properties": [:]],
            ]
        }
    }

    private static func anthropicTurn(_ content: [[String: Any]]) -> AIChatTurn {
        let text = content.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined(separator: "\n")
        let calls = content.compactMap { block -> AIToolCall? in
            guard block["type"] as? String == "tool_use",
                  let id = block["id"] as? String,
                  let name = block["name"] as? String else { return nil }
            return AIToolCall(id: id, name: name, arguments: argumentString(block["input"]))
        }
        let cleaned = content.filter { block in
            block["type"] as? String != "text" || !((block["text"] as? String) ?? "").isEmpty
        }
        return AIChatTurn(
            text: text,
            toolCalls: calls,
            assistantPayload: ["role": "assistant", "content": cleaned.isEmpty ? [["type": "text", "text": "Done."]] : cleaned]
        )
    }

    private static func assistantPayload(text: String, calls: [AIToolCall]) -> [String: Any] {
        var payload: [String: Any] = ["role": "assistant"]
        payload["content"] = text.isEmpty && !calls.isEmpty ? NSNull() : text
        if !calls.isEmpty {
            payload["tool_calls"] = calls.map { call in
                [
                    "id": call.id,
                    "type": "function",
                    "function": ["name": call.name, "arguments": call.arguments],
                ]
            }
        }
        return payload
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
}
