import Foundation

struct PlanVersion: Codable, Equatable, Identifiable {
    var id = UUID()
    var date: Date
    var reason: String
    var plan: TrainingPlan
}

@Observable
final class PlanStore {
    private(set) var plan: TrainingPlan?
    private(set) var originalPlan: TrainingPlan?
    private(set) var versions: [PlanVersion] = []
    private let fileURL: URL
    private let originalURL: URL
    private let versionsURL: URL

    var canUndo: Bool { !versions.isEmpty }

    init() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = folder.appendingPathComponent("training-plan.json")
        originalURL = folder.appendingPathComponent("training-plan-original.json")
        versionsURL = folder.appendingPathComponent("plan-versions.json")
        load()
    }

    func save(_ plan: TrainingPlan) {
        self.plan = plan
        guard let data = try? JSONEncoder().encode(plan) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func rememberOriginal(_ plan: TrainingPlan) {
        originalPlan = plan
        versions = []
        guard let data = try? JSONEncoder().encode(plan) else { return }
        try? data.write(to: originalURL, options: .atomic)
        try? FileManager.default.removeItem(at: versionsURL)
    }

    func checkpoint(_ reason: String) {
        guard let plan else { return }
        versions.append(PlanVersion(date: Date(), reason: reason, plan: plan))
        if versions.count > 30 { versions.removeFirst(versions.count - 30) }
        persistVersions()
    }

    @discardableResult
    func undo() -> PlanVersion? {
        guard let last = versions.popLast() else { return nil }
        save(last.plan)
        persistVersions()
        return last
    }

    @discardableResult
    func restoreOriginal() -> Bool {
        guard let originalPlan else { return false }
        checkpoint("Before restoring the original plan")
        save(originalPlan)
        return true
    }

    func clear() {
        plan = nil
        originalPlan = nil
        versions = []
        try? FileManager.default.removeItem(at: fileURL)
        try? FileManager.default.removeItem(at: originalURL)
        try? FileManager.default.removeItem(at: versionsURL)
    }

    func updateSession(on date: Date, kind: SessionKind? = nil, mutate: (inout PlanSession) -> Void) -> PlanSession? {
        guard var plan, let index = index(in: plan, on: date, kind: kind) else { return nil }
        mutate(&plan.sessions[index])
        save(plan)
        return plan.sessions[index]
    }

    func moveSession(from: Date, to: Date, kind: SessionKind? = nil) -> Bool {
        guard var plan else { return false }
        let calendar = Calendar.current
        let fromDay = calendar.startOfDay(for: from)
        let toDay = calendar.startOfDay(for: to)
        let moving = plan.sessions.indices.filter { index in
            calendar.isDate(plan.sessions[index].date, inSameDayAs: fromDay)
                && (kind == nil || plan.sessions[index].kind == kind)
        }
        guard !moving.isEmpty else { return false }

        if kind == nil {
            for index in plan.sessions.indices where calendar.isDate(plan.sessions[index].date, inSameDayAs: toDay) {
                plan.sessions[index].date = fromDay
            }
        } else {
            plan.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: toDay) && $0.kind == .rest }
        }
        for id in moving.map({ plan.sessions[$0].id }) {
            if let index = plan.sessions.firstIndex(where: { $0.id == id }) {
                plan.sessions[index].date = toDay
            }
        }
        if !plan.sessions.contains(where: { calendar.isDate($0.date, inSameDayAs: fromDay) }) {
            plan.sessions.append(Self.restSession(on: fromDay))
        }
        plan.sessions.sort { $0.date < $1.date }
        save(plan)
        return true
    }

    func setRest(on date: Date) -> PlanSession? {
        guard var plan else { return nil }
        let calendar = Calendar.current
        let day = calendar.startOfDay(for: date)
        guard plan.sessions.contains(where: { calendar.isDate($0.date, inSameDayAs: day) }) else { return nil }
        plan.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: day) }
        let rest = Self.restSession(on: day)
        plan.sessions.append(rest)
        plan.sessions.sort { $0.date < $1.date }
        save(plan)
        return rest
    }

    func addSession(_ session: PlanSession) -> Bool {
        guard var plan else { return false }
        let calendar = Calendar.current
        if session.kind != .rest {
            plan.sessions.removeAll { calendar.isDate($0.date, inSameDayAs: session.date) && $0.kind == .rest }
        }
        plan.sessions.append(session)
        plan.sessions.sort { $0.date < $1.date }
        save(plan)
        return true
    }

    func removeSession(on date: Date, kind: SessionKind?) -> PlanSession? {
        guard var plan, let index = index(in: plan, on: date, kind: kind) else { return nil }
        let removed = plan.sessions.remove(at: index)
        let calendar = Calendar.current
        if !plan.sessions.contains(where: { calendar.isDate($0.date, inSameDayAs: date) }) {
            plan.sessions.append(Self.restSession(on: calendar.startOfDay(for: date)))
            plan.sessions.sort { $0.date < $1.date }
        }
        save(plan)
        return removed
    }

    private func index(in plan: TrainingPlan, on date: Date, kind: SessionKind?) -> Int? {
        let calendar = Calendar.current
        let sameDay = plan.sessions.indices.filter { calendar.isDate(plan.sessions[$0].date, inSameDayAs: date) }
        if let kind { return sameDay.first { plan.sessions[$0].kind == kind } }
        return sameDay.first { plan.sessions[$0].kind != .rest } ?? sameDay.first
    }

    static func restSession(on day: Date) -> PlanSession {
        PlanSession(
            date: day,
            kind: .rest,
            title: "Rest",
            purpose: "Recovery",
            why: "A rest day lets the previous training settle before the next hard session.",
            intensity: "easy",
            durationMinutes: 0
        )
    }

    private func load() {
        if let data = try? Data(contentsOf: fileURL) {
            plan = try? JSONDecoder().decode(TrainingPlan.self, from: data)
        }
        if let data = try? Data(contentsOf: originalURL) {
            originalPlan = try? JSONDecoder().decode(TrainingPlan.self, from: data)
        }
        if let data = try? Data(contentsOf: versionsURL) {
            versions = (try? JSONDecoder().decode([PlanVersion].self, from: data)) ?? []
        }
    }

    private func persistVersions() {
        guard let data = try? JSONEncoder().encode(versions) else { return }
        try? data.write(to: versionsURL, options: .atomic)
    }
}
