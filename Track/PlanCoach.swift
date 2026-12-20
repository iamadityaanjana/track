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
    var liveThinking = ""
    var liveText = ""
    var liveStatus = ""
    var liveTick = 0

    private var history: [[String: Any]] = []
    private var sendID: UUID?
    private var thinkingBuffer = ""
    private var lastEmit = Date.distantPast
    private let calendar = Calendar.current
    private weak var chatStore: ChatStore?

    func attach(_ chatStore: ChatStore) {
        self.chatStore = chatStore
        if !isSending { loadActive() }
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
        cancelInFlight()
        _ = chatStore?.startNew()
        messages = []
        history = []
    }

    func openChat(_ id: UUID) {
        cancelInFlight()
        chatStore?.open(id)
        loadActive()
    }

    private func cancelInFlight() {
        sendID = nil
        isSending = false
        errorMessage = nil
        resetLive()
    }

    private func resetLive() {
        liveThinking = ""
        liveText = ""
        liveStatus = ""
        thinkingBuffer = ""
    }

    private func handle(_ event: AIStreamEvent, id: UUID) {
        guard sendID == id else { return }
        switch event {
        case .thinking(let piece):
            thinkingBuffer += piece
        case .text(let piece):
            liveText += piece
        }
        let now = Date()
        guard now.timeIntervalSince(lastEmit) > 0.08 else { return }
        lastEmit = now
        liveThinking = String(thinkingBuffer.suffix(420))
        liveTick += 1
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
        let id = UUID()
        sendID = id
        isSending = true
        errorMessage = nil
        resetLive()
        liveStatus = "Thinking"
        defer {
            if sendID == id {
                isSending = false
                sendID = nil
                resetLive()
            }
        }

        let system = """
        You are Track's training coach.
        Think briefly, then act. Do the change with a tool instead of describing it or asking for confirmation.
        Call several tools in one turn when a request needs several edits.
        A day can hold a run and a light gym session. Keep gym light on run days and protect the long run.
        Every change must still lead to the race goal distance by race day.
        Answer from the digest when you can. Read a day only when it is not in the digest.
        After tools finish, reply in under 50 words with what changed.
        Dates use YYYY-MM-DD. Today is \(iso(Date())) (\(Date().formatted(.dateTime.weekday(.wide)))).
        Goals: \(athlete.profile.goals.map(\.title).joined(separator: ", ")).
        Next 7 days:
        \(digest(planStore.plan))
        """

        do {
            for round in 0..<5 {
                guard sendID == id else { return }
                liveText = ""
                let turn = try await AIChatClient.turn(
                    settings: settings,
                    system: system,
                    messages: preparedHistory(for: settings.provider),
                    onEvent: { [weak self] event in self?.handle(event, id: id) }
                )
                guard sendID == id else { return }
                AIUsageLog.record(
                    provider: settings.provider.rawValue,
                    model: settings.model,
                    purpose: "chat",
                    promptChars: system.count + trimmed.count,
                    replyChars: turn.text.count
                )
                AILog.debug("round \(round) · tools \(turn.toolCalls.map(\.name)) · text \(turn.text.count) chars")
                if turn.toolCalls.isEmpty {
                    appendAssistantReply(turn.text)
                    return
                }
                if round == 4 {
                    appendAssistantReply(turn.text.isEmpty ? "I made the changes I could. Ask me to continue if you want more." : turn.text)
                    return
                }

                liveStatus = turn.toolCalls.map { toolLabel($0.name) }.joined(separator: " · ")
                liveTick += 1
                await applyToolTurn(
                    turn,
                    provider: settings.provider,
                    planStore: planStore,
                    taskStore: taskStore,
                    athlete: athlete,
                    settings: settings,
                    generator: generator
                )
                liveStatus = "Thinking"
                thinkingBuffer = ""
                liveThinking = ""
            }
        } catch {
            guard sendID == id else { return }
            AILog.debug("chat failed: \(error.localizedDescription)")
            errorMessage = error.localizedDescription
            messages.append(CoachMessage(isUser: false, text: error.localizedDescription))
            persist(titleHint: nil)
        }
    }

    private func toolLabel(_ name: String) -> String {
        switch name {
        case "get_plan": "Reading plan"
        case "get_day", "list_calendar_day": "Reading day"
        case "update_session": "Updating session"
        case "move_session": "Moving session"
        case "set_rest_day": "Setting rest day"
        case "add_session": "Adding session"
        case "remove_session": "Removing session"
        case "open_calendar": "Opening calendar"
        case "generate_plan": "Starting plan"
        default: "Working"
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
    ) async {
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
            let match = (args["match_kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            guard let updated = planStore.updateSession(on: date, kind: match, mutate: { session in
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
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            guard planStore.moveSession(from: from, to: to, kind: kind) else { return "Could not move that session." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            return "Moved \(kind?.rawValue ?? "the day's sessions") from \(iso(from)) to \(iso(to))."
        case "add_session":
            guard let date = date(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard planStore.plan != nil else { return "No plan yet. Generate a plan first." }
            let kind = SessionKind(rawValue: (args["kind"] as? String ?? "").lowercased()) ?? .gym
            let title = args["title"] as? String ?? (kind == .gym ? "Light strength" : "Run")
            let session = PlanSession(
                date: date,
                kind: kind,
                title: title,
                purpose: args["purpose"] as? String ?? title,
                why: args["why"] as? String ?? "Added by your coach.",
                intensity: args["intensity"] as? String ?? (kind == .gym ? "moderate" : "easy"),
                durationMinutes: int(args["durationMinutes"]) ?? (kind == .gym ? 30 : 40),
                distanceKm: double(args["distanceKm"]),
                pace: args["pace"] as? String
            )
            guard planStore.addSession(session) else { return "Could not add that session." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            return "Added \(title) on \(iso(date))."
        case "remove_session":
            guard let date = date(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            guard let removed = planStore.removeSession(on: date, kind: kind) else { return "No matching session on that date." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            return "Removed \(removed.title) from \(iso(date))."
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
        let today = calendar.startOfDay(for: Date())
        let upcoming = plan.sessions.filter { $0.date >= today }.prefix(14).map { session in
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
