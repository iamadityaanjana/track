import Foundation

@Observable
final class PlanStore {
    private(set) var plan: TrainingPlan?
    private let fileURL: URL

    init() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = folder.appendingPathComponent("training-plan.json")
        load()
    }

    func save(_ plan: TrainingPlan) {
        self.plan = plan
        guard let data = try? JSONEncoder().encode(plan) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func clear() {
        plan = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    func updateSession(on date: Date, mutate: (inout PlanSession) -> Void) -> PlanSession? {
        guard var plan else { return nil }
        let calendar = Calendar.current
        guard let index = plan.sessions.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: date) }) else { return nil }
        mutate(&plan.sessions[index])
        save(plan)
        return plan.sessions[index]
    }

    func moveSession(from: Date, to: Date) -> Bool {
        guard var plan else { return false }
        let calendar = Calendar.current
        guard let fromIndex = plan.sessions.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: from) }) else { return false }
        if let toIndex = plan.sessions.firstIndex(where: { calendar.isDate($0.date, inSameDayAs: to) }) {
            plan.sessions[toIndex].date = calendar.startOfDay(for: from)
            plan.sessions[fromIndex].date = calendar.startOfDay(for: to)
        } else {
            plan.sessions[fromIndex].date = calendar.startOfDay(for: to)
        }
        plan.sessions.sort { $0.date < $1.date }
        save(plan)
        return true
    }

    func setRest(on date: Date) -> PlanSession? {
        updateSession(on: date) { session in
            session.kind = .rest
            session.title = "Rest"
            session.purpose = "Recovery"
            session.why = "A rest day lets the previous training settle before the next hard session."
            session.intensity = "easy"
            session.durationMinutes = 0
            session.distanceKm = nil
            session.pace = nil
            session.exercises = []
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        plan = try? JSONDecoder().decode(TrainingPlan.self, from: data)
    }
}
