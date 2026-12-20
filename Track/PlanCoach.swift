import Foundation

struct CoachMessage: Identifiable, Equatable {
    var id = UUID()
    var isUser: Bool
    var text: String
    var widgets: [ChatWidget] = []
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
    private var pendingWidgets: [ChatWidget] = []
    private var turnChangedPlan = false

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
        messages = session.messages.map { CoachMessage(id: $0.id, isUser: $0.isUser, text: $0.text, widgets: $0.widgets ?? []) }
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
        generator: PlanGenerator,
        activity: ActivityStore,
        health: HealthStore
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
        pendingWidgets = []
        turnChangedPlan = false
        liveStatus = "Thinking"
        defer {
            if sendID == id {
                isSending = false
                sendID = nil
                resetLive()
            }
        }

        let system = """
        You are Track's training coach with full control of the plan and calendar.
        Think briefly, then act with tools. Never describe a change without making it.
        Small changes (one session edit, move, time change, skip, swap, duplicate, add, remove) apply right away.
        Deleting calendar activities uses delete_activities, which asks the athlete to confirm in the chat.
        Big changes (shift_schedule, block_days, regenerate_range, change_goal, restore_original) only create a preview. The athlete taps Apply in the chat, so after calling one, tell them to review the preview.
        Call several tools in one turn when a request needs several edits. After edits, call check_schedule.
        Use show_day or show_week when the athlete asks to see a day or week; the chat renders a card.
        Use training_stats, predict_race, weekly_review, and health_summary to answer progress questions with real numbers.
        If the athlete reports how they feel, illness, travel, or busy days, log it with log_check_in or block_days and adjust.
        A day can hold a run and a light gym session. Keep gym light on run days and protect the long run.
        Every change must still lead to the race goal distance by race day. Never raise weekly km more than 10%.
        Answer from the digest when you can. Read a day only when it is not in the digest.
        Reply in markdown, under 60 words, saying what changed. Use **bold** for session names.
        Dates use YYYY-MM-DD. Today is \(iso(Date())) (\(Date().formatted(.dateTime.weekday(.wide)))).
        Goals: \(athlete.profile.goals.map(\.title).joined(separator: ", ")).
        Undo available: \(planStore.canUndo ? "yes" : "no").
        Next 7 days:
        \(digest(planStore.plan))
        """

        do {
            for round in 0..<8 {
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
                if round == 7 {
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
                    generator: generator,
                    activity: activity,
                    health: health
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
        case "get_day", "list_calendar_day", "show_day": "Reading day"
        case "show_week": "Reading week"
        case "update_session", "replace_exercise", "set_session_time": "Updating session"
        case "move_session", "swap_days", "postpone_session", "duplicate_session": "Moving session"
        case "shift_schedule", "block_days", "regenerate_range", "change_goal", "restore_original": "Preparing preview"
        case "set_rest_day", "skip_session": "Setting rest day"
        case "add_session": "Adding session"
        case "remove_session": "Removing session"
        case "open_calendar": "Opening calendar"
        case "generate_plan": "Starting plan"
        case "check_schedule": "Checking schedule"
        case "undo": "Undoing"
        case "training_stats", "weekly_review": "Reading progress"
        case "predict_race": "Predicting race"
        case "health_summary": "Reading Apple Health"
        case "delete_activities": "Preparing delete"
        case "log_check_in", "mark_session": "Logging"
        default: "Working"
        }
    }

    private func persist(titleHint: String?) {
        chatStore?.save(messages: messages, titleHint: titleHint)
    }

    private func appendAssistantReply(_ raw: String) {
        let reply = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        var text = reply.isEmpty ? "Done." : reply
        var widgets = pendingWidgets
        if turnChangedPlan, !widgets.contains(where: { if case .preview = $0 { return true } else { return false } }) {
            text += "\n\nSay **undo** to revert."
        }
        pendingWidgets = []
        turnChangedPlan = false
        widgets = widgets.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
        messages.append(CoachMessage(isUser: false, text: text, widgets: widgets))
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
        generator: PlanGenerator,
        activity: ActivityStore,
        health: HealthStore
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
                    generator: generator,
                    activity: activity,
                    health: health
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
                    generator: generator,
                    activity: activity,
                    health: health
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
        generator: PlanGenerator,
        activity: ActivityStore,
        health: HealthStore
    ) async -> String {
        let args = (try? JSONSerialization.jsonObject(with: Data(call.arguments.utf8))) as? [String: Any] ?? [:]
        let profile = athlete.profile

        func commit(_ plan: TrainingPlan, reason: String) -> String {
            if !turnChangedPlan { planStore.checkpoint(reason) }
            let (adjusted, notes) = ScheduleEngine.autoAdjust(plan)
            planStore.save(adjusted)
            taskStore.replacePlanSessions(adjusted.sessions)
            turnChangedPlan = true
            let issues = ScheduleEngine.issues(in: adjusted, profile: profile)
            var reply = "Applied."
            if !notes.isEmpty { reply += " Auto-adjusted: " + notes.joined(separator: " ") }
            if !issues.isEmpty { reply += " Remaining warnings: " + issues.prefix(3).joined(separator: " ") }
            return reply
        }

        func preview(_ title: String, _ plan: TrainingPlan, notes: [String]) -> String {
            let (adjusted, autoNotes) = ScheduleEngine.autoAdjust(plan)
            guard let current = planStore.plan else { return "No plan yet." }
            let changes = ScheduleEngine.diff(current, adjusted)
            if changes.isEmpty { return "That change would not alter the plan." }
            let lines = changes.prefix(14).map { "\(ScheduleEngine.label($0.date)): \($0.before) → \($0.after)" }
            let warnings = ScheduleEngine.issues(in: adjusted, profile: profile)
            let card = SchedulePreview(title: title, lines: Array(lines), warnings: Array((notes + autoNotes + warnings).prefix(5)), plan: adjusted)
            pendingWidgets.append(.preview(card))
            return "Preview ready with \(changes.count) changed days. Not applied yet; the athlete must tap Apply.\n" + lines.joined(separator: "\n")
        }

        switch call.name {
        case "get_plan":
            return planSummary(planStore.plan)
        case "get_day":
            guard let date = parseDate(args["date"]) else { return "Missing date." }
            return daySummary(planStore.plan, on: date)
        case "show_day":
            guard let date = parseDate(args["date"]) else { return "Missing date." }
            pendingWidgets.append(.day(date))
            return daySummary(planStore.plan, on: date)
        case "show_week":
            let start = parseDate(args["start"]) ?? ScheduleEngine.weekStart(Date())
            pendingWidgets.append(.week(ScheduleEngine.weekStart(start)))
            guard let plan = planStore.plan else { return "No plan yet." }
            let end = calendar.date(byAdding: .day, value: 6, to: ScheduleEngine.weekStart(start)) ?? start
            return plan.sessions.filter { $0.date >= ScheduleEngine.weekStart(start) && $0.date <= end }
                .map { "\(iso($0.date)) \($0.kind.rawValue) \($0.title) \($0.durationMinutes)m" }.joined(separator: "\n")
        case "update_session":
            guard let date = parseDate(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard var plan = planStore.plan else { return "No plan yet. Generate a plan first." }
            let match = (args["match_kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            guard let index = sessionIndex(in: plan, on: date, kind: match) else { return "No session on that date." }
            var session = plan.sessions[index]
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
            if let time = args["time"] as? String, let minutes = Self.minutes(from: time) { session.startMinutes = minutes }
            plan.sessions[index] = session
            let result = commit(plan, reason: "Edited \(session.title)")
            pendingWidgets.append(.day(date))
            return "Updated \(iso(date)): \(session.title). \(result)"
        case "set_session_time":
            guard let date = parseDate(args["date"]), let time = args["time"] as? String, let minutes = Self.minutes(from: time) else { return "Need date and time like 07:30 or 6pm." }
            guard var plan = planStore.plan else { return "No plan yet." }
            let match = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            guard let index = sessionIndex(in: plan, on: date, kind: match) else { return "No session on that date." }
            plan.sessions[index].startMinutes = minutes
            let duration = plan.sessions[index].durationMinutes
            let result = commit(plan, reason: "Changed time")
            pendingWidgets.append(.day(date))
            return "\(plan.sessions[index].title) on \(iso(date)) now starts at \(time) for \(duration) min. \(result)"
        case "replace_exercise":
            guard let date = parseDate(args["date"]), let from = args["from"] as? String, let to = args["to"] as? String else { return "Need date, from, and to." }
            guard var plan = planStore.plan, let index = sessionIndex(in: plan, on: date, kind: .gym) else { return "No gym session on that date." }
            guard let exerciseIndex = plan.sessions[index].exercises.firstIndex(where: { $0.name.lowercased().contains(from.lowercased()) }) else {
                return "No exercise matching \(from). Exercises: " + plan.sessions[index].exercises.map(\.name).joined(separator: ", ")
            }
            plan.sessions[index].exercises[exerciseIndex].name = to
            if let sets = int(args["sets"]) { plan.sessions[index].exercises[exerciseIndex].sets = sets }
            if let reps = args["reps"] as? String { plan.sessions[index].exercises[exerciseIndex].reps = reps }
            let result = commit(plan, reason: "Replaced \(from)")
            pendingWidgets.append(.day(date))
            return "Replaced \(from) with \(to). \(result)"
        case "move_session":
            guard let from = parseDate(args["fromDate"]), let to = parseDate(args["toDate"]) else { return "Missing dates. Use YYYY-MM-DD, today, or tomorrow." }
            guard planStore.plan != nil else { return "No plan yet. Generate a plan first." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            if !turnChangedPlan { planStore.checkpoint("Moved session") }
            guard planStore.moveSession(from: from, to: to, kind: kind) else { return "Could not move that session." }
            taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            turnChangedPlan = true
            pendingWidgets.append(.day(to))
            let issues = planStore.plan.map { ScheduleEngine.issues(in: $0, profile: profile) } ?? []
            return "Moved \(kind?.rawValue ?? "the day's sessions") from \(iso(from)) to \(iso(to))." + (issues.isEmpty ? "" : " Warnings: " + issues.prefix(3).joined(separator: " "))
        case "swap_days":
            guard let first = parseDate(args["first"]), let second = parseDate(args["second"]), let plan = planStore.plan else { return "Need two dates and a plan." }
            let result = commit(ScheduleEngine.swap(plan, first, second), reason: "Swapped days")
            pendingWidgets.append(.week(ScheduleEngine.weekStart(first)))
            return "Swapped \(iso(first)) and \(iso(second)). \(result)"
        case "skip_session":
            guard let date = parseDate(args["date"]), let plan = planStore.plan else { return "Need a date and a plan." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            for session in plan.sessions(on: date) where session.kind != .rest && (kind == nil || session.kind == kind) {
                activity.mark(session, status: .skipped)
            }
            let result = commit(ScheduleEngine.skip(plan, on: date, kind: kind), reason: "Skipped session")
            return "Skipped \(iso(date)). \(result)"
        case "postpone_session":
            guard let date = parseDate(args["date"]), let plan = planStore.plan else { return "Need a date and a plan." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            let (changed, error) = ScheduleEngine.postpone(plan, on: date, kind: kind)
            if let error { return error }
            let result = commit(changed, reason: "Postponed session")
            pendingWidgets.append(.week(ScheduleEngine.weekStart(date)))
            return "Postponed. \(result)"
        case "duplicate_session":
            guard let date = parseDate(args["date"]), let to = parseDate(args["toDate"]), let plan = planStore.plan else { return "Need date and toDate." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            let (changed, error) = ScheduleEngine.duplicate(plan, on: date, kind: kind, to: to)
            if let error { return error }
            let result = commit(changed, reason: "Duplicated session")
            pendingWidgets.append(.day(to))
            return "Duplicated to \(iso(to)). \(result)"
        case "shift_schedule":
            guard let days = int(args["days"]), days != 0, let plan = planStore.plan else { return "Need a non-zero number of days." }
            let from = parseDate(args["from"]) ?? calendar.startOfDay(for: Date())
            return preview("Shift schedule \(days > 0 ? "forward" : "back") \(abs(days)) day\(abs(days) == 1 ? "" : "s")", ScheduleEngine.shift(plan, by: days, from: from), notes: [])
        case "block_days":
            guard let from = parseDate(args["from"]), let plan = planStore.plan else { return "Need a start date." }
            let to = parseDate(args["to"]) ?? from
            let reason = args["reason"] as? String ?? "Unavailable"
            let (changed, notes) = ScheduleEngine.blockOut(plan, from: from, to: to, reason: reason)
            return preview("\(reason): \(ScheduleEngine.label(from)) to \(ScheduleEngine.label(to))", changed, notes: notes)
        case "regenerate_range":
            guard let from = parseDate(args["from"]), let plan = planStore.plan else { return "Need a start date." }
            let to = parseDate(args["to"]) ?? calendar.date(byAdding: .day, value: 13, to: from) ?? from
            let instruction = args["instruction"] as? String ?? "Rebuild these days to fit the goal."
            guard settings.hasKey else { return "Add an API key in Settings first." }
            do {
                let rebuilt = try await generator.rebuild(range: (from, to), instruction: instruction, profile: profile, settings: settings, current: plan)
                return preview("Rebuild \(ScheduleEngine.label(from)) to \(ScheduleEngine.label(to))", rebuilt, notes: [])
            } catch {
                return "Could not rebuild: \(error.localizedDescription)"
            }
        case "change_goal":
            guard let goalName = args["goal"] as? String, let goal = FitnessGoal(rawValue: goalName) ?? FitnessGoal.allCases.first(where: { $0.title.lowercased() == goalName.lowercased() }) else {
                return "Goal must be one of: " + FitnessGoal.allCases.map(\.rawValue).joined(separator: ", ")
            }
            let performance = args["performance"] as? String ?? profile.targets.first(where: { $0.goal == goal })?.performance ?? ""
            let targetDate = parseDate(args["date"]) ?? profile.targets.first(where: { $0.goal == goal })?.targetDate ?? calendar.date(byAdding: .weekOfYear, value: 12, to: Date()) ?? Date()
            var updated = profile
            if !updated.goals.contains(goal) { updated.goals.append(goal) }
            updated.targets.removeAll { $0.goal == goal }
            updated.targets.append(GoalTarget(goal: goal, targetDate: targetDate, performance: performance))
            athlete.update { $0 = updated }
            guard settings.hasKey else { return "Goal saved. Add an API key to rebuild the plan." }
            generator.start(profile: updated, settings: settings, planStore: planStore, taskStore: taskStore)
            return "Goal set to \(goal.title) \(performance) on \(iso(targetDate)). A new plan is being generated in the background; the old plan stays available with restore_original."
        case "add_session":
            guard let date = parseDate(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard var plan = planStore.plan else { return "No plan yet. Generate a plan first." }
            let kind = SessionKind(rawValue: (args["kind"] as? String ?? "").lowercased()) ?? .gym
            let title = args["title"] as? String ?? (kind == .gym ? "Light strength" : "Run")
            var session = PlanSession(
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
            if let time = args["time"] as? String { session.startMinutes = Self.minutes(from: time) }
            if let exercises = args["exercises"] as? [[String: Any]] {
                session.exercises = exercises.map {
                    PlanExercise(name: $0["name"] as? String ?? "Exercise", sets: int($0["sets"]) ?? 3, reps: ($0["reps"] as? String) ?? "\(int($0["reps"]) ?? 10)", restSeconds: int($0["restSeconds"]) ?? 60)
                }
            }
            plan.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: date) && $0.kind == .rest }
            plan.sessions.append(session)
            let result = commit(plan, reason: "Added \(title)")
            pendingWidgets.append(.day(date))
            return "Added \(title) on \(iso(date)). \(result)"
        case "remove_session":
            guard let date = parseDate(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard var plan = planStore.plan else { return "No plan yet." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            guard let index = sessionIndex(in: plan, on: date, kind: kind) else { return "No matching session on that date." }
            let removed = plan.sessions.remove(at: index)
            let result = commit(plan, reason: "Removed \(removed.title)")
            return "Removed \(removed.title) from \(iso(date)). \(result)"
        case "set_rest_day":
            guard let date = parseDate(args["date"]) else { return "Missing date. Use YYYY-MM-DD, today, or tomorrow." }
            guard let plan = planStore.plan else { return "No plan yet. Generate a plan first." }
            let result = commit(ScheduleEngine.skip(plan, on: date, kind: nil), reason: "Rest day")
            return "\(iso(date)) is now a rest day. \(result)"
        case "check_schedule":
            guard let plan = planStore.plan else { return "No plan yet." }
            let issues = ScheduleEngine.issues(in: plan, profile: profile)
            return issues.isEmpty ? "No conflicts. Recovery days and load limits are respected." : issues.joined(separator: "\n")
        case "undo":
            guard let version = planStore.undo() else { return "Nothing to undo." }
            taskStore.replacePlanSessions(version.plan.sessions)
            return "Undid: \(version.reason)."
        case "delete_activities":
            guard let day = parseDate(args["date"]) else { return "Need a date." }
            var wanted = (args["titles"] as? [String] ?? []).map { $0.lowercased() }
            if let single = args["title"] as? String { wanted.append(single.lowercased()) }
            let all = taskStore.tasks(on: day)
            let tasks = wanted.isEmpty ? all : all.filter { task in wanted.contains { task.title.lowercased().contains($0) || $0.contains(task.title.lowercased()) } }
            guard !tasks.isEmpty else {
                return "Nothing on \(iso(day)) matches. That day has: " + (all.isEmpty ? "nothing" : all.map(\.title).joined(separator: ", "))
            }
            let card = DeletePreview(
                lines: tasks.map { "\($0.title) · \($0.timeRangeText)" },
                taskIDs: tasks.map(\.id),
                sessionIDs: tasks.compactMap(\.planSessionID),
                day: day
            )
            pendingWidgets.append(.deleteConfirm(card))
            return "Delete preview shown for \(tasks.count) item(s) on \(iso(day)). Nothing is deleted until the athlete taps Delete in the chat."
        case "restore_original":
            guard let original = planStore.originalPlan, let current = planStore.plan else { return "No original plan stored." }
            return preview("Restore the original plan", original, notes: ["Current edits will be replaced. Undo stays available."])
                + (ScheduleEngine.diff(current, original).isEmpty ? "" : "")
        case "mark_session":
            guard let date = parseDate(args["date"]), let plan = planStore.plan else { return "Need a date and a plan." }
            let kind = (args["kind"] as? String).flatMap { SessionKind(rawValue: $0.lowercased()) }
            let status: SessionStatus = (args["status"] as? String)?.lowercased() == "skipped" ? .skipped : .done
            let sessions = plan.sessions(on: date).filter { $0.kind != .rest && (kind == nil || $0.kind == kind) }
            guard !sessions.isEmpty else { return "No session on that date." }
            for session in sessions {
                activity.mark(session, status: status, minutes: int(args["minutes"]), km: double(args["km"]))
            }
            return "Marked \(sessions.map(\.title).joined(separator: ", ")) as \(status.rawValue)."
        case "log_check_in":
            let today = calendar.startOfDay(for: Date())
            var checkIn = activity.checkIn(on: today) ?? CheckIn(date: today, energy: 3, sleep: 3, soreness: 2, stress: 2, illness: false, note: "")
            if let value = int(args["energy"]) { checkIn.energy = min(max(value, 1), 5) }
            if let value = int(args["sleep"]) { checkIn.sleep = min(max(value, 1), 5) }
            if let value = int(args["soreness"]) { checkIn.soreness = min(max(value, 1), 5) }
            if let value = int(args["stress"]) { checkIn.stress = min(max(value, 1), 5) }
            if let value = args["illness"] as? Bool { checkIn.illness = value }
            if let value = args["note"] as? String { checkIn.note = value }
            activity.save(checkIn)
            pendingWidgets.append(.checkIn)
            return "Check-in saved. Readiness \(Int(checkIn.readiness * 100))%. \(checkIn.advice)"
        case "training_stats":
            pendingWidgets.append(.stats)
            return statsSummary(plan: planStore.plan, activity: activity, health: health)
        case "weekly_review":
            pendingWidgets.append(.stats)
            return weeklyReview(plan: planStore.plan, activity: activity, health: health)
        case "predict_race":
            guard let goal = profile.goals.first(where: { $0.isRace }) else { return "No race goal set." }
            guard let prediction = RacePredictor.predict(goal: goal, target: profile.targets.first(where: { $0.goal == goal }), health: health, plan: planStore.plan, activity: activity, profile: profile) else {
                return "Not enough data. Add a recent PB or current pace, or connect Apple Health."
            }
            pendingWidgets.append(.prediction)
            var text = "Predicted \(goal.title): \(prediction.predictedText) (confidence \(prediction.confidence), based on \(prediction.basis))."
            if let gap = prediction.gapText { text += " \(gap)." }
            if !prediction.suggestions.isEmpty { text += "\n" + prediction.suggestions.joined(separator: "\n") }
            return text
        case "health_summary":
            if !health.authorized { return "Apple Health is not connected. The athlete can connect it from the Progress screen." }
            await health.refresh()
            pendingWidgets.append(.health)
            return healthSummary(health)
        case "list_calendar_day":
            guard let date = parseDate(args["date"]) else { return "Missing date." }
            let tasks = taskStore.tasks(on: date)
            if tasks.isEmpty { return "No calendar tasks on \(iso(date))." }
            return tasks.map { "\($0.title) \($0.timeRangeText)" }.joined(separator: "\n")
        case "add_calendar_task":
            guard let date = parseDate(args["date"]), let title = args["title"] as? String else { return "Need date and title." }
            let startMinutes = (args["time"] as? String).flatMap(Self.minutes(from:)) ?? 9 * 60
            let duration = int(args["durationMinutes"]) ?? 60
            let start = calendar.date(byAdding: .minute, value: startMinutes, to: date) ?? date
            taskStore.add(title: title, start: start, end: start.addingTimeInterval(Double(duration * 60)), repeatRule: .never, icon: .fallback)
            return "Added \(title) on \(iso(date))."
        case "open_calendar":
            wantsCalendar = true
            return "Calendar opened."
        case "generate_plan":
            guard settings.hasKey else { return "Add an API key in Settings first." }
            if generator.isGenerating { return "A plan is already being generated." }
            generator.start(profile: profile, settings: settings, planStore: planStore, taskStore: taskStore)
            return "Plan generation started. New days will appear on the calendar as each block finishes."
        default:
            return "Unknown tool."
        }
    }

    func applyPreview(_ id: UUID, planStore: PlanStore, taskStore: TaskStore) {
        for index in messages.indices {
            for widgetIndex in messages[index].widgets.indices {
                if case .preview(var card) = messages[index].widgets[widgetIndex], card.id == id, !card.applied, !card.discarded {
                    planStore.checkpoint(card.title)
                    planStore.save(card.plan)
                    taskStore.replacePlanSessions(card.plan.sessions)
                    card.applied = true
                    messages[index].widgets[widgetIndex] = .preview(card)
                    messages.append(CoachMessage(isUser: false, text: "Applied **\(card.title)**. Say **undo** to revert."))
                    history.append(["role": "assistant", "content": "Applied \(card.title)."])
                    persist(titleHint: nil)
                    return
                }
            }
        }
    }

    func confirmDelete(_ id: UUID, planStore: PlanStore, taskStore: TaskStore) {
        updateDeleteCard(id) { card in
            if var plan = planStore.plan, !card.sessionIDs.isEmpty {
                planStore.checkpoint("Deleted activities")
                plan.sessions.removeAll { card.sessionIDs.contains($0.id) }
                planStore.save(ScheduleEngine.normalized(plan))
                taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
            }
            for taskID in card.taskIDs {
                if let task = taskStore.tasks.first(where: { $0.id == taskID }) {
                    taskStore.delete(task, on: card.day, allOccurrences: false)
                }
            }
            card.applied = true
            messages.append(CoachMessage(isUser: false, text: "Deleted \(card.lines.count) item\(card.lines.count == 1 ? "" : "s"). Say **undo** to restore plan sessions."))
            history.append(["role": "assistant", "content": "Deleted \(card.lines.count) items."])
            return card
        }
    }

    func cancelDelete(_ id: UUID) {
        updateDeleteCard(id) { card in
            card.discarded = true
            return card
        }
    }

    private func updateDeleteCard(_ id: UUID, _ change: (inout DeletePreview) -> DeletePreview) {
        for index in messages.indices {
            for widgetIndex in messages[index].widgets.indices {
                if case .deleteConfirm(var card) = messages[index].widgets[widgetIndex], card.id == id, !card.applied, !card.discarded {
                    card = change(&card)
                    messages[index].widgets[widgetIndex] = .deleteConfirm(card)
                    persist(titleHint: nil)
                    return
                }
            }
        }
    }

    func discardPreview(_ id: UUID) {
        for index in messages.indices {
            for widgetIndex in messages[index].widgets.indices {
                if case .preview(var card) = messages[index].widgets[widgetIndex], card.id == id {
                    card.discarded = true
                    messages[index].widgets[widgetIndex] = .preview(card)
                    persist(titleHint: nil)
                    return
                }
            }
        }
    }

    private func sessionIndex(in plan: TrainingPlan, on date: Date, kind: SessionKind?) -> Int? {
        let sameDay = plan.sessions.indices.filter { calendar.isDate(plan.sessions[$0].date, inSameDayAs: date) }
        if let kind { return sameDay.first { plan.sessions[$0].kind == kind } }
        return sameDay.first { plan.sessions[$0].kind != .rest } ?? sameDay.first
    }

    static func minutes(from text: String) -> Int? {
        let value = text.lowercased().trimmingCharacters(in: .whitespaces)
        let pm = value.contains("pm")
        let am = value.contains("am")
        let digits = value.replacingOccurrences(of: "am", with: "").replacingOccurrences(of: "pm", with: "").trimmingCharacters(in: .whitespaces)
        let parts = digits.split(separator: ":").compactMap { Int($0) }
        guard var hour = parts.first else { return nil }
        let minute = parts.count > 1 ? parts[1] : 0
        if pm, hour < 12 { hour += 12 }
        if am, hour == 12 { hour = 0 }
        guard (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    private func statsSummary(plan: TrainingPlan?, activity: ActivityStore, health: HealthStore) -> String {
        let weekStart = ScheduleEngine.weekStart(Date())
        let weekEnd = calendar.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let week = activity.completion(plan: plan, from: weekStart, to: weekEnd)
        let plannedKm = plan?.sessions.filter { $0.date >= weekStart && $0.date <= weekEnd }.compactMap(\.distanceKm).reduce(0, +) ?? 0
        let actualKm = health.runs.filter { $0.start >= weekStart }.compactMap(\.km).reduce(0, +)
        var lines = [
            "This week: \(week.done)/\(week.planned) sessions done, \(week.missed) missed.",
            "Planned km this week: \(String(format: "%.1f", plannedKm)). Apple Health km this week: \(String(format: "%.1f", actualKm)).",
            "Streak: \(activity.streak(plan: plan)) training days.",
        ]
        if let plan {
            let weeks = ScheduleEngine.weeklyKm(plan).suffix(6).map { "\(ScheduleEngine.label($0.start)): \(String(format: "%.1f", $0.km)) km" }
            lines.append("Planned weekly km: " + weeks.joined(separator: ", "))
        }
        return lines.joined(separator: "\n")
    }

    private func weeklyReview(plan: TrainingPlan?, activity: ActivityStore, health: HealthStore) -> String {
        guard let plan else { return "No plan yet." }
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -7, to: today) ?? today
        let stats = activity.completion(plan: plan, from: start, to: today)
        let missed = plan.sessions.filter { $0.kind != .rest && $0.date >= start && $0.date < today && activity.log(for: $0)?.status != .done }
        var lines = ["Last 7 days: \(stats.done) done, \(stats.missed) missed of \(stats.planned) planned."]
        if !missed.isEmpty {
            lines.append("Missed: " + missed.map { "\(ScheduleEngine.label($0.date)) \($0.title)" }.joined(separator: ", "))
        }
        let plannedKm = plan.sessions.filter { $0.date >= start && $0.date < today }.compactMap(\.distanceKm).reduce(0, +)
        let actualKm = health.runs.filter { $0.start >= start }.compactMap(\.km).reduce(0, +)
        lines.append("Planned \(String(format: "%.1f", plannedKm)) km, recorded \(String(format: "%.1f", actualKm)) km.")
        let hardDays = plan.sessions.filter { $0.date >= start && $0.date < today && $0.isHard }.count
        if hardDays >= 4 { lines.append("Load warning: \(hardDays) hard days in a week.") }
        let nextStart = today
        let nextEnd = calendar.date(byAdding: .day, value: 6, to: today) ?? today
        let nextKm = plan.sessions.filter { $0.date >= nextStart && $0.date <= nextEnd }.compactMap(\.distanceKm).reduce(0, +)
        lines.append("Next 7 days plan \(String(format: "%.1f", nextKm)) km.")
        if stats.missed >= 2 { lines.append("Suggestion: do not add the missed km on top of next week; keep next week at or below plan.") }
        return lines.joined(separator: "\n")
    }

    private func healthSummary(_ health: HealthStore) -> String {
        var lines: [String] = []
        if let value = health.restingHR { lines.append("Resting HR \(Int(value)) bpm") }
        if let value = health.hrv { lines.append("HRV \(Int(value)) ms") }
        if let value = health.vo2Max { lines.append("VO2 max \(String(format: "%.1f", value))") }
        if let value = health.sleepHours { lines.append("Sleep last night \(String(format: "%.1f", value)) h") }
        if let value = health.stepsToday { lines.append("Steps today \(Int(value))") }
        let recent = health.workouts.prefix(5).map { "\(ScheduleEngine.label($0.start)) \($0.name) \($0.minutes)m\($0.km.map { String(format: " %.1f km", $0) } ?? "")\($0.paceText.map { " \($0)" } ?? "")" }
        if !recent.isEmpty { lines.append("Recent workouts: " + recent.joined(separator: "; ")) }
        return lines.isEmpty ? "No Health data yet." : lines.joined(separator: "\n")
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

    private func parseDate(_ value: Any?) -> Date? {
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
