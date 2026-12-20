import Foundation

struct ScheduleChange: Equatable {
    var date: Date
    var before: String
    var after: String
}

struct ScheduleProposal {
    var title: String
    var plan: TrainingPlan
    var changes: [ScheduleChange]
    var warnings: [String]
}

enum ScheduleEngine {
    static let calendar = Calendar.current

    // MARK: Rules

    static func issues(in plan: TrainingPlan, profile: AthleteProfile) -> [String] {
        var found: [String] = []
        let days = Dictionary(grouping: plan.sessions) { calendar.startOfDay(for: $0.date) }
        for (day, sessions) in days.sorted(by: { $0.key < $1.key }) {
            let active = sessions.filter { $0.kind != .rest }
            if active.count > 2 {
                found.append("\(label(day)) has \(active.count) sessions; keep at most a run and a gym session.")
            }
            let kinds = active.map(\.kind)
            if kinds.filter({ $0 == .run }).count > 1 {
                found.append("\(label(day)) has two runs.")
            }
            if active.filter(\.isHard).count > 1 {
                found.append("\(label(day)) stacks two hard sessions.")
            }
            let weekday = calendar.component(.weekday, from: day)
            if profile.restWeekdays.contains(weekday), !active.isEmpty {
                found.append("\(label(day)) is one of your rest days but has training.")
            }
            if let next = calendar.date(byAdding: .day, value: 1, to: day),
               let tomorrow = days[next], tomorrow.contains(where: { $0.kind == .run && $0.isHard }),
               active.contains(where: { $0.kind == .gym && $0.isHeavyLegs }) {
                found.append("\(label(day)) has heavy legs the day before a hard run.")
            }
            if active.contains(where: { $0.kind == .run && $0.isHard }),
               active.contains(where: { $0.kind == .gym && $0.isHeavyLegs }) {
                found.append("\(label(day)) has heavy legs on a hard run day.")
            }
        }
        found.append(contentsOf: loadWarnings(in: plan))
        return found
    }

    static func loadWarnings(in plan: TrainingPlan) -> [String] {
        let weeks = weeklyKm(plan)
        var warnings: [String] = []
        for index in 1..<max(weeks.count, 1) where index < weeks.count {
            let previous = weeks[index - 1].km
            let current = weeks[index].km
            if previous >= 8, current > previous * 1.15 {
                warnings.append("Week of \(label(weeks[index].start)) jumps from \(km(previous)) to \(km(current)) km, over the 10% build rule.")
            }
        }
        return warnings
    }

    static func weeklyKm(_ plan: TrainingPlan) -> [(start: Date, km: Double)] {
        var totals: [Date: Double] = [:]
        for session in plan.sessions where session.kind == .run || session.kind == .hybrid {
            let start = weekStart(session.date)
            totals[start, default: 0] += session.distanceKm ?? 0
        }
        return totals.keys.sorted().map { ($0, totals[$0] ?? 0) }
    }

    // MARK: Operations (pure: return a new plan)

    static func shift(_ plan: TrainingPlan, by days: Int, from: Date) -> TrainingPlan {
        var copy = plan
        let start = calendar.startOfDay(for: from)
        var vacated: Set<Date> = []
        for index in copy.sessions.indices where copy.sessions[index].date >= start {
            vacated.insert(calendar.startOfDay(for: copy.sessions[index].date))
            copy.sessions[index].date = calendar.date(byAdding: .day, value: days, to: copy.sessions[index].date) ?? copy.sessions[index].date
        }
        if days > 0 {
            for offset in 0..<days {
                if let day = calendar.date(byAdding: .day, value: offset, to: start) {
                    copy.sessions.append(PlanStore.restSession(on: day))
                }
            }
        }
        copy.endDate = calendar.date(byAdding: .day, value: days, to: copy.endDate) ?? copy.endDate
        return normalized(copy)
    }

    static func skip(_ plan: TrainingPlan, on date: Date, kind: SessionKind?) -> TrainingPlan {
        var copy = plan
        let day = calendar.startOfDay(for: date)
        copy.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: day) && (kind == nil || $0.kind == kind) }
        return normalized(copy)
    }

    static func postpone(_ plan: TrainingPlan, on date: Date, kind: SessionKind?) -> (TrainingPlan, String?) {
        let day = calendar.startOfDay(for: date)
        let moving = plan.sessions.filter { calendar.isDate($0.date, inSameDayAs: day) && $0.kind != .rest && (kind == nil || $0.kind == kind) }
        guard let session = moving.first else { return (plan, "Nothing to postpone on \(label(day)).") }
        guard let target = nextOpenDay(in: plan, after: day, for: session) else {
            return (plan, "No open day in the next two weeks for \(session.title).")
        }
        var copy = skip(plan, on: day, kind: session.kind)
        var moved = session
        moved.date = target
        copy.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: target) && $0.kind == .rest }
        copy.sessions.append(moved)
        return (normalized(copy), nil)
    }

    static func duplicate(_ plan: TrainingPlan, on date: Date, kind: SessionKind?, to target: Date) -> (TrainingPlan, String?) {
        let day = calendar.startOfDay(for: date)
        let targetDay = calendar.startOfDay(for: target)
        guard var session = plan.sessions.first(where: { calendar.isDate($0.date, inSameDayAs: day) && $0.kind != .rest && (kind == nil || $0.kind == kind) }) else {
            return (plan, "No session to duplicate on \(label(day)).")
        }
        session.id = UUID()
        session.date = targetDay
        var copy = plan
        copy.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: targetDay) && $0.kind == .rest }
        copy.sessions.append(session)
        return (normalized(copy), nil)
    }

    static func swap(_ plan: TrainingPlan, _ first: Date, _ second: Date) -> TrainingPlan {
        var copy = plan
        let a = calendar.startOfDay(for: first)
        let b = calendar.startOfDay(for: second)
        for index in copy.sessions.indices {
            if calendar.isDate(copy.sessions[index].date, inSameDayAs: a) {
                copy.sessions[index].date = b
            } else if calendar.isDate(copy.sessions[index].date, inSameDayAs: b) {
                copy.sessions[index].date = a
            }
        }
        return normalized(copy)
    }

    /// Marks a date range as unavailable and moves the displaced training to open days after it.
    static func blockOut(_ plan: TrainingPlan, from: Date, to: Date, reason: String) -> (TrainingPlan, [String]) {
        var copy = plan
        var notes: [String] = []
        let start = calendar.startOfDay(for: from)
        let end = calendar.startOfDay(for: to)
        let displaced = copy.sessions
            .filter { $0.kind != .rest && $0.date >= start && $0.date <= end }
            .sorted { ($0.isHard ? 0 : 1, $0.date) < ($1.isHard ? 0 : 1, $1.date) }
        copy.sessions.removeAll { $0.date >= start && $0.date <= end }
        var day = start
        while day <= end {
            var rest = PlanStore.restSession(on: day)
            rest.title = reason.isEmpty ? "Unavailable" : reason
            rest.purpose = reason.isEmpty ? "No training" : reason
            copy.sessions.append(rest)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? end.addingTimeInterval(86400)
        }
        for session in displaced {
            if session.kind == .recovery || (!session.isHard && session.kind == .run && (session.distanceKm ?? 0) < 5) {
                notes.append("Dropped \(session.title) on \(label(session.date)); easy sessions are skipped when days are lost.")
                continue
            }
            if let target = nextOpenDay(in: copy, after: end, for: session) {
                var moved = session
                moved.date = target
                copy.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: target) && $0.kind == .rest }
                copy.sessions.append(moved)
                notes.append("Moved \(session.title) from \(label(session.date)) to \(label(target)).")
            } else {
                notes.append("Could not rehome \(session.title) from \(label(session.date)).")
            }
        }
        return (normalized(copy), notes)
    }

    /// Fixes what rules can fix without asking: trims overloaded days and moves heavy legs off hard-run days.
    static func autoAdjust(_ plan: TrainingPlan) -> (TrainingPlan, [String]) {
        var copy = plan
        var notes: [String] = []
        let days = Set(copy.sessions.map { calendar.startOfDay(for: $0.date) }).sorted()
        for day in days {
            var sessions = copy.sessions.filter { calendar.isDate($0.date, inSameDayAs: day) && $0.kind != .rest }
            if sessions.count > 2 {
                let keep = sessions.sorted { rank($0) < rank($1) }.prefix(2).map(\.id)
                for extra in sessions where !keep.contains(extra.id) {
                    copy.sessions.removeAll { $0.id == extra.id }
                    notes.append("Removed \(extra.title) from \(label(day)); a day holds at most two sessions.")
                }
                sessions = copy.sessions.filter { calendar.isDate($0.date, inSameDayAs: day) && $0.kind != .rest }
            }
            let runs = sessions.filter { $0.kind == .run }
            if runs.count > 1, let shorter = runs.min(by: { ($0.distanceKm ?? 0) < ($1.distanceKm ?? 0) }) {
                copy.sessions.removeAll { $0.id == shorter.id }
                notes.append("Removed the second run on \(label(day)).")
            }
            if let gym = sessions.first(where: { $0.kind == .gym && $0.isHeavyLegs }),
               let next = calendar.date(byAdding: .day, value: 1, to: day),
               copy.sessions.contains(where: { calendar.isDate($0.date, inSameDayAs: next) && $0.kind == .run && $0.isHard })
                || sessions.contains(where: { $0.kind == .run && $0.isHard }) {
                if let index = copy.sessions.firstIndex(where: { $0.id == gym.id }) {
                    copy.sessions[index].intensity = "easy"
                    copy.sessions[index].exercises = copy.sessions[index].exercises.map { exercise in
                        var light = exercise
                        light.sets = min(exercise.sets, 2)
                        return light
                    }
                    notes.append("Made \(gym.title) on \(label(day)) light because a hard run is next.")
                }
            }
        }
        return (normalized(copy), notes)
    }

    // MARK: Diff and helpers

    static func diff(_ before: TrainingPlan, _ after: TrainingPlan) -> [ScheduleChange] {
        let days = Set((before.sessions + after.sessions).map { calendar.startOfDay(for: $0.date) }).sorted()
        return days.compactMap { day in
            let old = summary(before.sessions(on: day))
            let new = summary(after.sessions(on: day))
            return old == new ? nil : ScheduleChange(date: day, before: old, after: new)
        }
    }

    static func summary(_ sessions: [PlanSession]) -> String {
        let active = sessions.filter { $0.kind != .rest }
        if active.isEmpty { return sessions.isEmpty ? "—" : (sessions.first?.title ?? "Rest") }
        return active.map { session in
            var text = session.title
            if let km = session.distanceKm { text += " \(kmText(km))" }
            else if session.durationMinutes > 0 { text += " \(session.durationMinutes)m" }
            if let time = session.timeText { text += " @\(time)" }
            return text
        }.joined(separator: " + ")
    }

    static func normalized(_ plan: TrainingPlan) -> TrainingPlan {
        var copy = plan
        let days = Set(copy.sessions.map { calendar.startOfDay(for: $0.date) })
        for day in days {
            let sessions = copy.sessions.filter { calendar.isDate($0.date, inSameDayAs: day) }
            if sessions.contains(where: { $0.kind != .rest }) {
                copy.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: day) && $0.kind == .rest }
            } else if sessions.count > 1 {
                let keep = sessions[0].id
                copy.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: day) && $0.id != keep }
            }
        }
        if let first = copy.sessions.map(\.date).min(), first < copy.startDate { copy.startDate = calendar.startOfDay(for: first) }
        copy.sessions.sort { ($0.date, rank($0)) < ($1.date, rank($1)) }
        return copy
    }

    private static func nextOpenDay(in plan: TrainingPlan, after day: Date, for session: PlanSession) -> Date? {
        for offset in 1...14 {
            guard let candidate = calendar.date(byAdding: .day, value: offset, to: day) else { continue }
            let sessions = plan.sessions(on: candidate)
            let active = sessions.filter { $0.kind != .rest }
            if active.contains(where: { $0.kind == session.kind }) { continue }
            if active.count >= 2 { continue }
            if session.isHard, active.contains(where: \.isHard) { continue }
            if session.isHard, let next = calendar.date(byAdding: .day, value: 1, to: candidate),
               plan.sessions(on: next).contains(where: \.isHard) { continue }
            if let previous = calendar.date(byAdding: .day, value: -1, to: candidate),
               session.isHard, plan.sessions(on: previous).contains(where: \.isHard) { continue }
            return candidate
        }
        return nil
    }

    private static func rank(_ session: PlanSession) -> Int {
        switch session.kind {
        case .run, .hybrid: session.isHard ? 0 : 1
        case .gym: 2
        case .recovery: 3
        case .rest: 4
        }
    }

    static func weekStart(_ date: Date) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        return calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: day) ?? day
    }

    static func label(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    private static func km(_ value: Double) -> String { String(format: "%.1f", value) }
    private static func kmText(_ value: Double) -> String { String(format: "%.1f km", value) }
}
