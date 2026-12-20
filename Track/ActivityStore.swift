import Foundation

enum SessionStatus: String, Codable {
    case done
    case skipped
}

struct SessionLog: Codable, Equatable, Identifiable {
    var id: UUID
    var date: Date
    var status: SessionStatus
    var actualMinutes: Int?
    var actualKm: Double?
    var note: String
}

struct CheckIn: Codable, Equatable, Identifiable {
    var date: Date
    var energy: Int
    var sleep: Int
    var soreness: Int
    var stress: Int
    var illness: Bool
    var note: String

    var id: Date { date }

    /// 0...1 where 1 is fully ready.
    var readiness: Double {
        let raw = Double(energy + sleep + (6 - soreness) + (6 - stress)) / 20
        return illness ? min(raw, 0.3) : raw
    }

    var advice: String {
        if illness { return "Illness logged. Rest or walk only until symptoms clear." }
        if readiness < 0.45 { return "Low readiness. Swap today's hard session for an easy run or mobility." }
        if readiness < 0.65 { return "Below par. Keep the session but drop the intensity one level." }
        return "Good to train as planned."
    }
}

@Observable
final class ActivityStore {
    private(set) var logs: [SessionLog] = []
    private(set) var checkIns: [CheckIn] = []
    private let calendar = Calendar.current

    init() {
        logs = LocalDatabase.load([SessionLog].self, from: "activity-log.json") ?? []
        checkIns = LocalDatabase.load([CheckIn].self, from: "check-ins.json") ?? []
    }

    func log(for session: PlanSession) -> SessionLog? {
        logs.first { $0.id == session.id }
    }

    func mark(_ session: PlanSession, status: SessionStatus, minutes: Int? = nil, km: Double? = nil, note: String = "") {
        logs.removeAll { $0.id == session.id }
        logs.append(SessionLog(id: session.id, date: session.date, status: status, actualMinutes: minutes, actualKm: km, note: note))
        LocalDatabase.save(logs, as: "activity-log.json")
    }

    func clear(_ session: PlanSession) {
        logs.removeAll { $0.id == session.id }
        LocalDatabase.save(logs, as: "activity-log.json")
    }

    func checkIn(on day: Date) -> CheckIn? {
        checkIns.first { calendar.isDate($0.date, inSameDayAs: day) }
    }

    func save(_ checkIn: CheckIn) {
        checkIns.removeAll { calendar.isDate($0.date, inSameDayAs: checkIn.date) }
        checkIns.append(checkIn)
        checkIns.sort { $0.date < $1.date }
        LocalDatabase.save(checkIns, as: "check-ins.json")
    }

    /// Consecutive planned training days, counting back from today, where every session was done.
    func streak(plan: TrainingPlan?) -> Int {
        guard let plan else { return 0 }
        var streak = 0
        var day = calendar.startOfDay(for: Date())
        if sessions(plan, on: day).contains(where: { log(for: $0)?.status != .done }) {
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        for _ in 0..<365 {
            let planned = sessions(plan, on: day)
            if !planned.isEmpty {
                guard planned.allSatisfy({ log(for: $0)?.status == .done }) else { break }
                streak += 1
            }
            day = calendar.date(byAdding: .day, value: -1, to: day) ?? day
        }
        return streak
    }

    func completion(plan: TrainingPlan?, from: Date, to: Date) -> (planned: Int, done: Int, missed: Int) {
        guard let plan else { return (0, 0, 0) }
        let today = calendar.startOfDay(for: Date())
        let sessions = plan.sessions.filter { $0.kind != .rest && $0.date >= from && $0.date <= to }
        let done = sessions.filter { log(for: $0)?.status == .done }.count
        let missed = sessions.filter { $0.date < today && log(for: $0)?.status != .done }.count
        return (sessions.count, done, missed)
    }

    private func sessions(_ plan: TrainingPlan, on day: Date) -> [PlanSession] {
        plan.sessions(on: day).filter { $0.kind != .rest }
    }
}
