import Foundation

struct CoachMessage: Identifiable, Equatable {
    var id = UUID()
    var isUser: Bool
    var text: String
}

@Observable
final class PlanCoach {
    var messages: [CoachMessage] = []
    var isSending = false
    var errorMessage: String?
    var wantsCalendar = false
    var composerSeed = ""

    private var history: [[String: Any]] = []
    private let calendar = Calendar.current
    private weak var chatStore: ChatStore?

    func attach(_ chatStore: ChatStore) {
        self.chatStore = chatStore
        loadActive()
    }

    func loadActive() {
        history = []
        guard let session = chatStore?.active else {
            messages = []
            return
        }
        messages = session.messages.map { CoachMessage(id: $0.id, isUser: $0.isUser, text: $0.text) }
        history = messages.map { ["role": $0.isUser ? "user" : "assistant", "content": $0.text] }
    }

    func startNewChat() {
        _ = chatStore?.startNew()
        messages = []
        history = []
    }

    func openChat(_ id: UUID) {
        chatStore?.open(id)
        loadActive()
    }

    func send(
        _ text: String,
        settings: AISettingsStore,
        planStore: PlanStore,
        taskStore: TaskStore,
        athlete: AthleteStore,
        generator: PlanGenerator
    ) async {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isSending else { return }
        guard settings.hasKey else {
            errorMessage = "Add an API key in Settings first."
            messages.append(CoachMessage(isUser: false, text: "Add an API key in Settings first."))
            persist(titleHint: nil)
            return
        }

        if chatStore?.active == nil {
            _ = chatStore?.startNew()
        }

        messages.append(CoachMessage(isUser: true, text: trimmed))
        history.append(["role": "user", "content": trimmed])
        persist(titleHint: trimmed)
        isSending = true
        errorMessage = nil
        defer { isSending = false }

        let system = """
        You are Track's training coach. Answer from the digest when you can.
        Call a tool only to change the plan, open the calendar, or read a day that is not in the digest.
        Keep replies under 60 words. Dates use YYYY-MM-DD. Today is \(iso(Date())).
        Goals: \(athlete.profile.goals.map(\.title).joined(separator: ", ")).
        Digest:
        \(digest(planStore.plan))
        """

        do {
            for round in 0..<4 {
                let turn = try await AIChatClient.turn(settings: settings, system: system, messages: preparedHistory(for: settings.provider))
                AIUsageLog.record(
                    provider: settings.provider.rawValue,
                    model: settings.model,
                    purpose: "chat",
                    promptChars: system.count + trimmed.count,
                    replyChars: turn.text.count
                )
                if turn.toolCalls.isEmpty {
                    appendAssistantReply(turn.text)
                    return
                }

                try await applyToolTurn(
                    turn,
                    provider: settings.provider,
                    planStore: planStore,
                    taskStore: taskStore,
                    athlete: athlete,
                    settings: settings,
                    generator: generator
                )

                if round == 3 {
                    let closing = try await AIChatClient.turn(settings: settings, system: system, messages: preparedHistory(for: settings.provider))
                    appendAssistantReply(closing.text.isEmpty ? "I made the plan changes. Ask me if you want more." : closing.text)
                    return
                }
            }
            appendAssistantReply("I stopped after several plan edits. Ask me to continue if you want more changes.")
        } catch {
            errorMessage = error.localizedDescription
            messages.append(CoachMessage(isUser: false, text: error.localizedDescription))
            persist(titleHint: nil)
        }
    }

    private func persist(titleHint: String?) {
        chatStore?.save(messages: messages, titleHint: titleHint)
    }

    private func appendAssistantReply(_ raw: String) {
        let reply = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = reply.isEmpty ? "Done." : reply
        messages.append(CoachMessage(isUser: false, text: text))
        history.append(["role": "assistant", "content": text])
        persist(titleHint: nil)
    }

    private func applyToolTurn(
        _ turn: AIChatTurn,
        provider: AIProvider,
        planStore: PlanStore,
        taskStore: TaskStore,
        athlete: AthleteStore,
        settings: AISettingsStore,
        generator: PlanGenerator
    ) async throws {
        if provider == .anthropic {
            history.append(turn.assistantPayload)
            var results: [[String: Any]] = []
            for call in turn.toolCalls {
                let result = await run(
                    call,
                    planStore: planStore,
                    taskStore: taskStore,
                    athlete: athlete,
                    settings: settings,
                    generator: generator
                )
                results.append([
                    "type": "tool_result",
                    "tool_use_id": call.id,
                    "content": result,
                ])
            }
            history.append(["role": "user", "content": results])
        } else {
            history.append(turn.assistantPayload)
            for call in turn.toolCalls {
                let result = await run(
                    call,
                    planStore: planStore,
                    taskStore: taskStore,
                    athlete: athlete,
                    settings: settings,
                    generator: generator
                )
                history.append([
                    "role": "tool",
                    "tool_call_id": call.id,
                    "content": result,
                ])
            }
        }
    }

    private func preparedHistory(for provider: AIProvider) -> [[String: Any]] {
        var items = trimmedHistory()
        if provider == .anthropic {
            items = sanitizedAnthropicHistory(items)
        }
        return items
    }

    private func trimmedHistory() -> [[String: Any]] {
        guard !history.isEmpty else { return [] }
        var start = max(history.count - 16, 0)
        while start > 0, !isPlainUserTurn(history[start]) {
            start -= 1
        }
        return Array(history[start...])
    }

    private func sanitizedAnthropicHistory(_ items: [[String: Any]]) -> [[String: Any]] {
        var cleaned: [[String: Any]] = []
        for item in items {
            let role = item["role"] as? String ?? "user"
            if role == "tool" { continue }
            if cleaned.isEmpty, role != "user" { continue }
            if let last = cleaned.last, last["role"] as? String == role, role == "assistant",
               last["content"] is String, item["content"] is String {
                cleaned[cleaned.count - 1] = item
                continue
            }
            cleaned.append(item)
        }
        if cleaned.first?["role"] as? String != "user" {
            cleaned.insert(["role": "user", "content": "Continue from the current plan."], at: 0)
        }
        return cleaned
    }

    private func isPlainUserTurn(_ item: [String: Any]) -> Bool {
        item["role"] as? String == "user" && item["content"] is String
    }

    private func digest(_ plan: TrainingPlan?) -> String {
        guard let plan else { return "No plan yet." }
        let today = calendar.startOfDay(for: Date())
        let end = calendar.date(byAdding: .day, value: 6, to: today) ?? today
        return plan.sessions
            .filter { $0.date >= today && $0.date <= end }
            .map { "\(iso($0.date)) \($0.kind.rawValue) \($0.title) \($0.durationMinutes)m" }
            .joined(separator: "; ")
    }

    private func run(
        _ call: AIToolCall,
        planStore: PlanStore,
        taskStore: TaskStore,
        athlete: AthleteStore,
        settings: AISettingsStore,
        generator: PlanGenerator
    ) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8))) as? [String: Any] ?? [:]

        switch call.name {
        case "get_plan":
            return planSummary(planStore.plan)
        case "get_day":
            guard let date = date(args["date"]) else { return "Missing date." }
            return daySummary(planStore.plan, on: date)
        case "update_session":
            guard let date = date(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard planStore.plan != nil else { return "No plan yet. Generate a plan first." }
            guard let updated = planStore.updateSession(on: date, mutate: { session in
                if let title = args["title"] as? String { session.title = title }
                if let kind = args["kind"] as? String, let value = SessionKind(rawValue: kind) { session.kind = value }
                if let duration = int(args["durationMinutes"]) { session.durationMinutes = duration }
                if let distance = double(args["distanceKm"]) { session.distanceKm = distance }
                if let pace = args["pace"] as? String { session.pace = pace }
                if let intensity = args["intensity"] as? String { session.intensity = intensity }
                if let purpose = args["purpose"] as? String { session.purpose = purpose }
                if let why = args["why"] as? String { session.why = why }
                if let warmup = args["warmup"] as? String { session.warmup = warmup }
                if let cooldown = args["cooldown"] as? String { session.cooldown = cooldown }
            }) else { return "No session on that date." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            return "Updated \(iso(updated.date)): \(updated.title)."
        case "move_session":
            guard let from = date(args["fromDate"]), let to = date(args["toDate"]) else { return "Missing dates. Use YYYY-MM-DD, today, or tomorrow." }
            guard planStore.plan != nil else { return "No plan yet. Generate a plan first." }
            guard planStore.moveSession(from: from, to: to) else { return "Could not move that session." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            return "Moved the session from \(iso(from)) to \(iso(to))."
        case "set_rest_day":
            guard let date = date(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard planStore.plan != nil else { return "No plan yet. Generate a plan first." }
            guard planStore.setRest(on: date) != nil else { return "No session on that date." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            return "\(iso(date)) is now a rest day."
        case "list_calendar_day":
            guard let date = date(args["date"]) else { return "Missing date." }
            let tasks = taskStore.tasks(on: date)
            if tasks.isEmpty { return "No calendar tasks on \(iso(date))." }
            return tasks.map { "\($0.title) \($0.timeRangeText)" }.joined(separator: "\n")
        case "open_calendar":
            wantsCalendar = true
            return "Calendar opened."
        case "generate_plan":
            guard settings.hasKey else { return "Add an API key in Settings first." }
            if generator.isGenerating { return "A plan is already being generated." }
            generator.start(profile: athlete.profile, settings: settings, planStore: planStore, taskStore: taskStore)
            return "Plan generation started. New days will appear on the calendar as each block finishes."
        default:
            return "Unknown tool."
        }
    }

    private func planSummary(_ plan: TrainingPlan?) -> String {
        guard let plan else { return "No plan yet." }
        let upcoming = plan.sessions.prefix(14).map { session in
            "\(iso(session.date)) \(session.kind.rawValue) \(session.title)"
        }.joined(separator: "\n")
        return "\(plan.summary)\n\(upcoming)"
    }

    private func daySummary(_ plan: TrainingPlan?, on date: Date) -> String {
        let sessions = plan?.sessions(on: date) ?? []
        if sessions.isEmpty { return "No plan session on \(iso(date))." }
        return sessions.map { session in
            var line = "\(session.title) · \(session.kind.rawValue) · \(session.durationMinutes) min · \(session.intensity)"
            if let km = session.distanceKm { line += " · \(km) km" }
            if let pace = session.pace { line += " · \(pace)" }
            line += "\n\(session.why)"
            return line
        }.joined(separator: "\n")
    }

    private func date(_ value: Any?) -> Date? {
        guard let raw = value as? String else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let today = calendar.startOfDay(for: Date())
        switch text.lowercased() {
        case "today":
            return today
        case "tomorrow":
            return calendar.date(byAdding: .day, value: 1, to: today)
        case "yesterday":
            return calendar.date(byAdding: .day, value: -1, to: today)
        default:
            break
        }

        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        if let parsed = formatter.date(from: String(text.prefix(10))) {
            return calendar.startOfDay(for: parsed)
        }

        let weekdayFormatter = DateFormatter()
        weekdayFormatter.locale = Locale(identifier: "en_US_POSIX")
        let names = weekdayFormatter.weekdaySymbols.map { $0.lowercased() } + weekdayFormatter.shortWeekdaySymbols.map { $0.lowercased() }
        if let index = names.firstIndex(of: text.lowercased()) {
            let weekday = (index % 7) + 1
            for offset in 0..<7 {
                if let day = calendar.date(byAdding: .day, value: offset, to: today),
                   calendar.component(.weekday, from: day) == weekday {
                    return day
                }
            }
        }
        return nil
    }

    private func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private func int(_ value: Any?) -> Int? {
        if let value = value as? Int { return value }
        if let value = value as? Double { return Int(value) }
        if let value = value as? String { return Int(value) }
        return nil
    }

    private func double(_ value: Any?) -> Double? {
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        if let value = value as? String { return Double(value) }
        return nil
    }
}
