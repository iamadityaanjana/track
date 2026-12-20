import Foundation
import UIKit

@Observable
final class PlanGenerator {
    var isGenerating = false
    var progressText = ""
    var errorMessage: String?

    private let calendar = Calendar.current
    private var streamedText = ""
    private var thinkingText = ""
    private var lastEmit = Date.distantPast
    private var daysBefore = 0

    private func handle(_ event: AIStreamEvent) {
        switch event {
        case .thinking(let piece): thinkingText += piece
        case .text(let piece): streamedText += piece
        }
        let now = Date()
        guard now.timeIntervalSince(lastEmit) > 0.3 else { return }
        lastEmit = now
        if streamedText.isEmpty {
            progressText = "Thinking about your plan"
        } else {
            let days = streamedText.components(separatedBy: "\"date\"").count - 1
            progressText = "Writing your plan · \(daysBefore + max(days, 0)) days"
        }
    }

    func start(
        profile: AthleteProfile,
        settings: AISettingsStore,
        planStore: PlanStore,
        taskStore: TaskStore
    ) {
        guard !isGenerating else { return }
        Task {
            do {
                try await generate(profile: profile, settings: settings, planStore: planStore, taskStore: taskStore)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func generate(
        profile: AthleteProfile,
        settings: AISettingsStore,
        planStore: PlanStore,
        taskStore: TaskStore
    ) async throws -> TrainingPlan {
        guard !isGenerating else { throw AIClientError.server("A plan is already being generated.") }
        isGenerating = true
        progressText = "Thinking about your plan"
        errorMessage = nil
        daysBefore = 0
        let backgroundID = UIApplication.shared.beginBackgroundTask(withName: "plan-generation")
        defer {
            isGenerating = false
            progressText = ""
            streamedText = ""
            thinkingText = ""
            if backgroundID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundID)
            }
        }

        let start = calendar.startOfDay(for: Date())
        let end = planEnd(from: start, profile: profile)
        let chunks = chunkRanges(from: start, to: end)
        var sessions: [PlanSession] = []
        var previousWeeklyKm = 0.0
        var previousLongRunKm = 0.0
        var summary = ""

        for (index, range) in chunks.enumerated() {
            let chunk = try await generateChunk(
                profile: profile,
                settings: settings,
                range: range,
                chunkIndex: index + 1,
                chunkCount: chunks.count,
                phase: phase(for: range, profile: profile),
                previousWeeklyKm: previousWeeklyKm,
                previousLongRunKm: previousLongRunKm
            )
            if summary.isEmpty, let text = chunk.summary, !text.isEmpty {
                summary = text
            }
            let mapped = map(chunk, range: range, profile: profile)
            sessions.append(contentsOf: mapped)
            let lastWeekStart = calendar.date(byAdding: .day, value: -6, to: range.end) ?? range.end
            let lastWeekRuns = mapped.filter { $0.date >= lastWeekStart }.compactMap(\.distanceKm)
            previousWeeklyKm = lastWeekRuns.reduce(0, +)
            previousLongRunKm = mapped.compactMap(\.distanceKm).max() ?? previousLongRunKm

            daysBefore = Set(sessions.map { calendar.startOfDay(for: $0.date) }).count
            let partial = TrainingPlan(
                createdAt: Date(),
                startDate: start,
                endDate: range.end,
                summary: summary.isEmpty ? "Building your plan." : summary,
                sessions: sessions.sorted { $0.date < $1.date }
            )
            planStore.save(partial)
            taskStore.replacePlanSessions(partial.sessions)
        }

        let plan = TrainingPlan(
            createdAt: Date(),
            startDate: start,
            endDate: end,
            summary: summary.isEmpty ? "A day-by-day plan built around your goals, schedule, and limits." : summary,
            sessions: sessions.sorted { $0.date < $1.date }
        )
        planStore.save(plan)
        planStore.rememberOriginal(plan)
        taskStore.replacePlanSessions(plan.sessions)
        return plan
    }

    /// Rebuilds one date range with the model and returns the merged plan without saving it.
    func rebuild(
        range: (Date, Date),
        instruction: String,
        profile: AthleteProfile,
        settings: AISettingsStore,
        current: TrainingPlan
    ) async throws -> TrainingPlan {
        let start = calendar.startOfDay(for: range.0)
        let end = calendar.startOfDay(for: range.1)
        let before = current.sessions.filter { $0.date < start }
        let weeklyKm = before.filter { $0.date >= (calendar.date(byAdding: .day, value: -7, to: start) ?? start) }.compactMap(\.distanceKm).reduce(0, +)
        let longest = current.sessions.filter { $0.date < start }.compactMap(\.distanceKm).max() ?? 0
        let chunk = try await generateChunk(
            profile: profile,
            settings: settings,
            range: (start, end),
            chunkIndex: 1,
            chunkCount: 1,
            phase: phase(for: (start, end), profile: profile) + ". Coach instruction: " + instruction,
            previousWeeklyKm: weeklyKm,
            previousLongRunKm: longest
        )
        var merged = current
        merged.sessions.removeAll { $0.date >= start && $0.date <= end }
        merged.sessions.append(contentsOf: map(chunk, range: (start, end), profile: profile))
        if end > merged.endDate { merged.endDate = end }
        return ScheduleEngine.normalized(merged)
    }

    private func generateChunk(
        profile: AthleteProfile,
        settings: AISettingsStore,
        range: (start: Date, end: Date),
        chunkIndex: Int,
        chunkCount: Int,
        phase: String,
        previousWeeklyKm: Double,
        previousLongRunKm: Double
    ) async throws -> GeneratedWeek {
        let system = """
        You are a running and strength coach. Return only JSON. No markdown.
        Think briefly. Start writing the JSON right away; the plan itself is the answer.
        Keep text fields short: title under 5 words, purpose and why one sentence each, warm-up and cooldown one line.
        Schema:
        {"summary":"one sentence","days":[{"date":"YYYY-MM-DD","sessions":[{"kind":"run|gym|recovery|rest","title":"","purpose":"","why":"","intensity":"easy|moderate|hard|race","durationMinutes":0,"distanceKm":0,"pace":"5:30/km","warmup":"","cooldown":"","exercises":[{"name":"","sets":3,"reps":"8-10","restSeconds":90}]}]}]}
        Rules:
        - One object per date in the range. Each date has 1 or 2 sessions.
        - A day can hold a run and a gym session. On those days the run comes first and the gym is light: short, moderate load, strength that supports running (core, glutes, single-leg, upper body).
        - Never put heavy leg work on a long-run day, the day before a long run, the day before a hard run, or in race week.
        - Rest days have a single rest session.
        - Set distance, duration, pace, intensity, and purpose for runs.
        - Gym sessions need exercises, sets, reps, and rest periods that match the available equipment.
        - Every training session needs a warm-up and cooldown. Rest and recovery can use short mobility.
        - Build running mileage about 5-10% a week with a deload week every fourth week, and progressive overload in the gym.
        - The plan must deliver the race goal: the long run grows week by week toward the race distance, and race day is a run of the full race distance at goal pace.
        - Respect weekly availability, preferred training days, rest days, injuries, and exercises to avoid.
        - Match the athlete's run days and gym days per week exactly.
        - distanceKm is 0 on non-run sessions. exercises is [] when there is no gym work.
        """

        let user = """
        Athlete profile:
        \(profileJSON(profile))

        Goal path:
        \(goalPath(profile: profile, blockEnd: range.end))

        Build block \(chunkIndex) of \(chunkCount). This block covers about one month.
        Phase: \(phase).
        Dates: \(iso(range.start)) through \(iso(range.end)).
        Last week of the previous block: \(String(format: "%.1f", previousWeeklyKm)) km. Longest run so far: \(String(format: "%.1f", previousLongRunKm)) km.
        Continue from those numbers; do not reset mileage.
        Session length target: \(profile.sessionDurationMinutes) minutes.
        """

        do {
            return try await requestChunk(settings: settings, system: system, user: user)
        } catch {
            guard shouldRetry(error) else { throw error }
            AILog.debug("plan block \(chunkIndex) retry after: \(error.localizedDescription)")
            return try await requestChunk(settings: settings, system: system, user: user)
        }
    }

    private func requestChunk(settings: AISettingsStore, system: String, user: String) async throws -> GeneratedWeek {
        streamedText = ""
        thinkingText = ""
        let text = try await AIClient.complete(
            settings: settings,
            system: system,
            user: user,
            maxTokens: 64000,
            onEvent: { [weak self] event in self?.handle(event) }
        )
        AILog.debug("plan block reply \(text.count) chars")
        return try decodeWeek(text)
    }

    private func shouldRetry(_ error: Error) -> Bool {
        if let client = error as? AIClientError {
            switch client {
            case .timedOut, .badResponse, .thinkingOnly:
                return true
            case .server(let message):
                let text = message.lowercased()
                return text.contains("timeout") || text.contains("overloaded") || text.contains("503") || text.contains("429")
            case .missingKey:
                return false
            }
        }
        if let url = error as? URLError {
            return url.code == .timedOut || url.code == .networkConnectionLost || url.code == .notConnectedToInternet
        }
        return false
    }

    private func decodeWeek(_ text: String) throws -> GeneratedWeek {
        let trimmed = text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let json = extractJSON(trimmed)
        guard let data = json.data(using: .utf8) else { throw AIClientError.badResponse }
        do {
            return try JSONDecoder().decode(GeneratedWeek.self, from: data)
        } catch {
            AILog.debug("plan decode failed: \(error) · head \(json.prefix(200))")
            throw AIClientError.badResponse
        }
    }

    private func extractJSON(_ text: String) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return text }
        return String(text[start...end])
    }

    private func map(_ week: GeneratedWeek, range: (start: Date, end: Date), profile: AthleteProfile) -> [PlanSession] {
        var byDate: [String: [GeneratedDay]] = [:]
        for day in week.days {
            for activity in day.activities {
                byDate[String(activity.date.prefix(10)), default: []].append(activity)
            }
        }

        var sessions: [PlanSession] = []
        var cursor = range.start
        while cursor <= range.end {
            var activities = byDate[iso(cursor)] ?? []
            if activities.count > 1 {
                activities.removeAll { SessionKind(rawValue: $0.kind) == .rest }
                activities.sort { order(SessionKind(rawValue: $0.kind)) < order(SessionKind(rawValue: $1.kind)) }
            }
            if activities.isEmpty {
                sessions.append(fallbackSession(on: cursor, profile: profile))
            } else {
                sessions.append(contentsOf: activities.prefix(2).map { session(from: $0, on: cursor, profile: profile) })
            }
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? range.end.addingTimeInterval(86400)
        }
        return sessions
    }

    private func order(_ kind: SessionKind?) -> Int {
        switch kind {
        case .run, .hybrid: 0
        case .gym: 1
        case .recovery: 2
        case .rest, nil: 3
        }
    }

    private func session(from generated: GeneratedDay, on day: Date, profile: AthleteProfile) -> PlanSession {
        let kind = SessionKind(rawValue: generated.kind) ?? fallbackKind(on: day, profile: profile)
        return PlanSession(
            date: day,
            kind: kind,
            title: generated.title,
            purpose: generated.purpose,
            why: generated.why.isEmpty ? "This session keeps the week moving toward your goal." : generated.why,
            intensity: generated.intensity,
            durationMinutes: kind == .rest ? 0 : generated.durationMinutes,
            distanceKm: (generated.distanceKm ?? 0) > 0 ? generated.distanceKm : nil,
            pace: generated.pace,
            warmup: generated.warmup ?? "",
            cooldown: generated.cooldown ?? "",
            exercises: (generated.exercises ?? []).map {
                PlanExercise(name: $0.name, sets: $0.sets, reps: $0.reps, restSeconds: $0.restSeconds)
            }
        )
    }

    private func fallbackSession(on day: Date, profile: AthleteProfile) -> PlanSession {
        let kind = fallbackKind(on: day, profile: profile)
        return PlanSession(
            date: day,
            kind: kind,
            title: defaultTitle(kind),
            purpose: defaultTitle(kind),
            why: "This day keeps the week balanced around your available training days.",
            intensity: kind == .rest ? "easy" : "moderate",
            durationMinutes: kind == .rest ? 0 : profile.sessionDurationMinutes
        )
    }

    private func fallbackKind(on day: Date, profile: AthleteProfile) -> SessionKind {
        let weekday = calendar.component(.weekday, from: day)
        if profile.restWeekdays.contains(weekday) { return .rest }
        if profile.needsRunning, profile.runDaysPerWeek == 7 { return .run }
        if !profile.preferredWeekdays.isEmpty && !profile.preferredWeekdays.contains(weekday) { return .recovery }
        return profile.needsRunning ? .run : .gym
    }

    private func defaultTitle(_ kind: SessionKind) -> String {
        switch kind {
        case .run: "Run"
        case .gym: "Gym"
        case .hybrid: "Run and gym"
        case .recovery: "Recovery"
        case .rest: "Rest"
        }
    }

    private func planEnd(from start: Date, profile: AthleteProfile) -> Date {
        let raceDates = profile.targets.filter { $0.goal.isRace }.map(\.targetDate)
        let latest = raceDates.max() ?? calendar.date(byAdding: .weekOfYear, value: 8, to: start) ?? start
        let capped = calendar.date(byAdding: .weekOfYear, value: 52, to: start) ?? latest
        let end = min(max(latest, calendar.date(byAdding: .day, value: 6, to: start) ?? start), capped)
        return calendar.startOfDay(for: end)
    }

    private func chunkRanges(from start: Date, to end: Date) -> [(start: Date, end: Date)] {
        var ranges: [(Date, Date)] = []
        var cursor = start
        while cursor <= end {
            let chunkEnd = min(calendar.date(byAdding: .day, value: 29, to: cursor) ?? end, end)
            ranges.append((cursor, chunkEnd))
            cursor = calendar.date(byAdding: .day, value: 1, to: chunkEnd) ?? end.addingTimeInterval(86400)
        }
        return ranges
    }

    private func phase(for range: (start: Date, end: Date), profile: AthleteProfile) -> String {
        let races = profile.targets.filter { $0.goal.isRace }.map { calendar.startOfDay(for: $0.targetDate) }
        if let race = races.first(where: { $0 >= range.start && $0 <= range.end }) {
            return "peak, taper over the final 1-2 weeks, race on \(iso(race))"
        }
        if let next = races.filter({ $0 > range.end }).min() {
            let weeks = (calendar.dateComponents([.day], from: range.end, to: next).day ?? 0) / 7
            if weeks <= 3 { return "peak block: biggest long runs and race-pace work, race is \(weeks) weeks after this block" }
            return "build for three weeks, then a deload week. Race is \(weeks) weeks after this block"
        }
        return "build for three weeks, then a deload week"
    }

    private func goalPath(profile: AthleteProfile, blockEnd: Date) -> String {
        let lines = profile.targets.compactMap { target -> String? in
            guard let distance = target.goal.raceDistanceKm else {
                return "\(target.goal.title) by \(iso(target.targetDate)): \(target.performance)"
            }
            let peakLongRun: Double
            switch target.goal {
            case .halfMarathon: peakLongRun = 19
            case .tenK: peakLongRun = 12
            default: peakLongRun = 7
            }
            var line = "\(target.goal.title) on \(iso(target.targetDate)): run \(String(format: "%.1f", distance)) km"
            if let seconds = Self.seconds(from: target.performance) {
                let pace = Int((Double(seconds) / distance).rounded())
                line += " in \(target.performance) (goal pace \(pace / 60):\(String(format: "%02d", pace % 60))/km)"
            }
            line += ". Peak long run about \(String(format: "%.0f", peakLongRun)) km two to three weeks before race day."
            return line
        }
        return lines.isEmpty ? "No race goal. Build general fitness and strength." : lines.joined(separator: "\n")
    }

    private static func seconds(from text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        case 2: return parts[0] * 60 + parts[1]
        default: return nil
        }
    }

    private func profileJSON(_ profile: AthleteProfile) -> String {
        let pace: String
        if let seconds = profile.currentPaceSecondsPerKm {
            pace = "\(seconds / 60):\(String(format: "%02d", seconds % 60))/km"
        } else {
            pace = "unknown"
        }
        let goals = profile.goals.map(\.title).joined(separator: ", ")
        let targets = profile.targets.map { "\($0.goal.title) on \(iso($0.targetDate)): \($0.performance)" }.joined(separator: "; ")
        let days = profile.preferredWeekdays.map(Weekday.short).joined(separator: ", ")
        let rest = profile.restWeekdays.map(Weekday.short).joined(separator: ", ")
        let equipment = profile.equipment.map(\.title).joined(separator: ", ")
        let pbs = profile.recentPBs.map { "\($0.goal.title) \($0.time)" }.joined(separator: ", ")
        return """
        goals: \(goals)
        targets: \(targets)
        weekly availability: \(profile.weeklyAvailability) days
        \(weekTemplate(profile))
        preferred days: \(days)
        rest days: \(rest)
        running experience: \(profile.runningExperience?.title ?? "unspecified")
        current pace: \(pace)
        recent PBs: \(pbs)
        gym experience: \(profile.gymExperience?.title ?? "unspecified")
        equipment: \(equipment)
        session duration: \(profile.sessionDurationMinutes) minutes
        injuries: \(profile.injuries.isEmpty ? "none" : profile.injuries)
        avoid: \(profile.avoidExercises.isEmpty ? "none" : profile.avoidExercises)
        """
    }

    private func weekTemplate(_ profile: AthleteProfile) -> String {
        let runs = profile.needsRunning ? (profile.runDaysPerWeek ?? profile.weeklyAvailability) : 0
        let gym = profile.gymDaysPerWeek ?? 2
        var line = "every week exactly: \(runs) run days and \(gym) gym days"
        if runs == 7 {
            line += ". Run every single day: most runs are short easy runs (20-35 min), one long run and at most two quality runs per week, no rest days"
        }
        if runs + gym > profile.weeklyAvailability {
            line += ". Stack light gym on easy run days (run first, gym second)"
        }
        return line
    }

    private func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
