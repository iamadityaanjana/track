import Foundation
import UIKit

@Observable
final class PlanGenerator {
    var isGenerating = false
    var progressText = ""
    var errorMessage: String?

    private let calendar = Calendar.current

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
        progressText = ""
        errorMessage = nil
        let backgroundID = UIApplication.shared.beginBackgroundTask(withName: "plan-generation")
        defer {
            isGenerating = false
            progressText = ""
            if backgroundID != .invalid {
                UIApplication.shared.endBackgroundTask(backgroundID)
            }
        }

        let start = calendar.startOfDay(for: Date())
        let end = planEnd(from: start, profile: profile)
        let chunks = chunkRanges(from: start, to: end)
        var sessions: [PlanSession] = []
        var previousKm = 0.0
        var summary = ""

        for (index, range) in chunks.enumerated() {
            let phase = phase(for: index, total: chunks.count, end: end, profile: profile)
            let chunk = try await generateChunk(
                profile: profile,
                settings: settings,
                range: range,
                chunkIndex: index + 1,
                chunkCount: chunks.count,
                phase: phase,
                previousKm: previousKm
            )
            if summary.isEmpty, let text = chunk.summary, !text.isEmpty {
                summary = text
            }
            let mapped = map(chunk, range: range, profile: profile)
            sessions.append(contentsOf: mapped)
            previousKm = mapped.compactMap(\.distanceKm).reduce(0, +)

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
        taskStore.replacePlanSessions(plan.sessions)
        return plan
    }

    private func generateChunk(
        profile: AthleteProfile,
        settings: AISettingsStore,
        range: (start: Date, end: Date),
        chunkIndex: Int,
        chunkCount: Int,
        phase: String,
        previousKm: Double
    ) async throws -> GeneratedWeek {
        let system = """
        You are a running and strength coach. Return only JSON. No markdown.
        Schema:
        {"summary":"one sentence","days":[{"date":"YYYY-MM-DD","kind":"run|gym|hybrid|recovery|rest","title":"","purpose":"","why":"","intensity":"easy|moderate|hard|race","durationMinutes":0,"distanceKm":0,"pace":"5:30/km","warmup":"","cooldown":"","exercises":[{"name":"","sets":3,"reps":"8-10","restSeconds":90}]}]}
        Rules:
        - Include every date in the requested range, one object per date.
        - Combine running and gym when the athlete has both kinds of goals.
        - Set distance, duration, pace, intensity, and purpose for runs.
        - Gym days need exercises, sets, reps, and rest periods that match available equipment.
        - Every training day needs a warm-up and cooldown. Rest and recovery days can use short mobility.
        - Use progressive running mileage and progressive overload in the gym.
        - Deload weeks reduce volume. Race taper weeks reduce volume and keep a little intensity.
        - Respect weekly availability, preferred training days, rest days, injuries, and exercises to avoid.
        - Explain why each workout exists in plain language.
        - distanceKm is 0 on non-run days. exercises is [] when there is no gym work.
        """

        let user = """
        Athlete profile:
        \(profileJSON(profile))

        Build block \(chunkIndex) of \(chunkCount). This block covers about one to two months.
        Phase: \(phase).
        Dates: \(iso(range.start)) through \(iso(range.end)).
        Previous block running distance: \(String(format: "%.1f", previousKm)) km.
        Session length target: \(profile.sessionDurationMinutes) minutes.
        """

        do {
            let text = try await AIClient.complete(settings: settings, system: system, user: user, maxTokens: 64000)
            return try decodeWeek(text)
        } catch {
            guard shouldRetry(error) else { throw error }
            let text = try await AIClient.complete(settings: settings, system: system, user: user, maxTokens: 64000)
            return try decodeWeek(text)
        }
    }

    private func shouldRetry(_ error: Error) -> Bool {
        if let client = error as? AIClientError {
            switch client {
            case .timedOut, .badResponse:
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
            throw AIClientError.server("The plan reply could not be read. Try generating again.")
        }
    }

    private func extractJSON(_ text: String) -> String {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return text }
        return String(text[start...end])
    }

    private func map(_ week: GeneratedWeek, range: (start: Date, end: Date), profile: AthleteProfile) -> [PlanSession] {
        var byDate: [String: GeneratedDay] = [:]
        for day in week.days {
            byDate[day.date] = day
        }

        var sessions: [PlanSession] = []
        var cursor = range.start
        while cursor <= range.end {
            let key = iso(cursor)
            let generated = byDate[key]
            let kind = SessionKind(rawValue: generated?.kind ?? "") ?? fallbackKind(on: cursor, profile: profile)
            sessions.append(
                PlanSession(
                    date: cursor,
                    kind: kind,
                    title: generated?.title ?? defaultTitle(kind),
                    purpose: generated?.purpose ?? defaultTitle(kind),
                    why: generated?.why ?? "This day keeps the week balanced around your available training days.",
                    intensity: generated?.intensity ?? (kind == .rest ? "easy" : "moderate"),
                    durationMinutes: generated?.durationMinutes ?? (kind == .rest ? 0 : profile.sessionDurationMinutes),
                    distanceKm: (generated?.distanceKm ?? 0) > 0 ? generated?.distanceKm : nil,
                    pace: generated?.pace,
                    warmup: generated?.warmup ?? "",
                    cooldown: generated?.cooldown ?? "",
                    exercises: (generated?.exercises ?? []).map {
                        PlanExercise(name: $0.name, sets: $0.sets, reps: $0.reps, restSeconds: $0.restSeconds)
                    }
                )
            )
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor) ?? range.end.addingTimeInterval(86400)
        }
        return sessions
    }

    private func fallbackKind(on day: Date, profile: AthleteProfile) -> SessionKind {
        let weekday = calendar.component(.weekday, from: day)
        if profile.restWeekdays.contains(weekday) { return .rest }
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
        let capped = calendar.date(byAdding: .weekOfYear, value: 16, to: start) ?? latest
        let end = min(max(latest, calendar.date(byAdding: .day, value: 6, to: start) ?? start), capped)
        return calendar.startOfDay(for: end)
    }

    private func chunkRanges(from start: Date, to end: Date) -> [(start: Date, end: Date)] {
        var ranges: [(Date, Date)] = []
        var cursor = start
        while cursor <= end {
            let chunkEnd = min(calendar.date(byAdding: .day, value: 59, to: cursor) ?? end, end)
            ranges.append((cursor, chunkEnd))
            cursor = calendar.date(byAdding: .day, value: 1, to: chunkEnd) ?? end.addingTimeInterval(86400)
        }
        return ranges
    }

    private func phase(for index: Int, total: Int, end: Date, profile: AthleteProfile) -> String {
        let hasRace = profile.goals.contains(where: \.isRace)
        if hasRace && index >= max(total - 2, 0) { return "taper" }
        if (index + 1) % 4 == 0 { return "deload" }
        return "build"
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

    private func iso(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
