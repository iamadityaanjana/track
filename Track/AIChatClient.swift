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
            "time": ["type": "string", "description": "Start time HH:mm"],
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
            "time": ["type": "string", "description": "Start time HH:mm"],
            "exercises": ["type": "array", "items": ["type": "object", "properties": ["name": ["type": "string"], "sets": ["type": "integer"], "reps": ["type": "string"], "restSeconds": ["type": "integer"]]]],
        ], required: ["date", "kind", "title"]),
        tool("remove_session", "Remove one session from a date. The day becomes rest if nothing is left.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
        ], required: ["date"]),
        tool("set_rest_day", "Turn a whole date into a rest day.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date"]),
        tool("show_day", "Show a day card in the chat with its sessions.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date"]),
        tool("show_week", "Show a week card in the chat.", [
            "start": ["type": "string", "description": "Any date in the week, YYYY-MM-DD"],
        ]),
        tool("set_session_time", "Change the start time of a session.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
            "time": ["type": "string", "description": "HH:mm 24h, or like 6pm"],
        ], required: ["date", "time"]),
        tool("replace_exercise", "Replace one exercise in a gym session, optionally changing sets and reps.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "from": ["type": "string"],
            "to": ["type": "string"],
            "sets": ["type": "integer"],
            "reps": ["type": "string"],
        ], required: ["date", "from", "to"]),
        tool("swap_days", "Swap all sessions between two dates.", [
            "first": ["type": "string", "description": "YYYY-MM-DD"],
            "second": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["first", "second"]),
        tool("skip_session", "Skip a session and log it as missed. The day becomes rest.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
        ], required: ["date"]),
        tool("postpone_session", "Move a session to the next open day that respects recovery rules.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
        ], required: ["date"]),
        tool("duplicate_session", "Copy a session to another date.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string", "description": "run, gym, recovery"],
            "toDate": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["date", "toDate"]),
        tool("shift_schedule", "Preview moving every session from a date onward forward or back by N days. Needs athlete confirmation.", [
            "days": ["type": "integer", "description": "Positive moves later, negative moves earlier"],
            "from": ["type": "string", "description": "YYYY-MM-DD, default today"],
        ], required: ["days"]),
        tool("block_days", "Preview marking a date range unavailable (travel, illness, busy) and rehoming the key sessions. Needs confirmation.", [
            "from": ["type": "string", "description": "YYYY-MM-DD"],
            "to": ["type": "string", "description": "YYYY-MM-DD, default same as from"],
            "reason": ["type": "string", "description": "Travel, Sick, Busy"],
        ], required: ["from"]),
        tool("regenerate_range", "Preview rebuilding a date range with the plan generator, for example after a goal change or several missed weeks. Needs confirmation.", [
            "from": ["type": "string", "description": "YYYY-MM-DD"],
            "to": ["type": "string", "description": "YYYY-MM-DD, default 14 days"],
            "instruction": ["type": "string"],
        ], required: ["from"]),
        tool("change_goal", "Change a goal's target time or date and regenerate the plan.", [
            "goal": ["type": "string", "description": "halfMarathon, tenK, fiveK, muscleBuilding, generalFitness"],
            "performance": ["type": "string", "description": "e.g. 1:59:00"],
            "date": ["type": "string", "description": "YYYY-MM-DD"],
        ], required: ["goal"]),
        tool("check_schedule", "Run deterministic checks: conflicts, recovery days, heavy legs before hard runs, weekly km jumps.", [:]),
        tool("undo", "Undo the last plan change.", [:]),
        tool("restore_original", "Preview restoring the plan as first generated.", [:]),
        tool("mark_session", "Log a session as done or skipped, with optional actual minutes and km.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "kind": ["type": "string"],
            "status": ["type": "string", "description": "done or skipped"],
            "minutes": ["type": "integer"],
            "km": ["type": "number"],
        ], required: ["date", "status"]),
        tool("log_check_in", "Save today's readiness check-in. Scores are 1 (worst) to 5 (best).", [
            "energy": ["type": "integer"],
            "sleep": ["type": "integer"],
            "soreness": ["type": "integer"],
            "stress": ["type": "integer"],
            "illness": ["type": "boolean"],
            "note": ["type": "string"],
        ]),
        tool("training_stats", "Planned vs done, weekly km, streak, and a stats card.", [:]),
        tool("weekly_review", "Last 7 days review: missed sessions, km, load, next week suggestion.", [:]),
        tool("predict_race", "Predict the race time from real runs, PBs, consistency, and VO2 max, and compare with the goal.", [:]),
        tool("health_summary", "Read Apple Health: resting HR, HRV, VO2 max, sleep, steps, recent workouts.", [:]),
        tool("delete_activities", "Prepare deleting calendar activities on a date: plan sessions and personal tasks. Shows a confirmation card; nothing is deleted until the athlete confirms.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "title": ["type": "string", "description": "One specific task or session title"],
            "titles": ["type": "array", "items": ["type": "string"], "description": "Several specific titles; omit both title and titles to delete everything on that day"],
        ], required: ["date"]),
        tool("add_calendar_task", "Add a personal calendar task.", [
            "date": ["type": "string", "description": "YYYY-MM-DD"],
            "title": ["type": "string"],
            "time": ["type": "string", "description": "HH:mm"],
            "durationMinutes": ["type": "integer"],
        ], required: ["date", "title"]),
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
