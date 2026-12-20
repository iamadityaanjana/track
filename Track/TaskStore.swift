import Foundation
import SwiftUI

enum RepeatRule: String, Codable, CaseIterable, Identifiable {
    case never
    case daily
    case weekly
    case monthly
    case yearly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .never: "Does not repeat"
        case .daily: "Every day"
        case .weekly: "Every week"
        case .monthly: "Every month"
        case .yearly: "Every year"
        }
    }

    var shortTitle: String {
        switch self {
        case .never: "Never"
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        case .yearly: "Yearly"
        }
    }
}

struct TrackTask: Identifiable, Codable, Equatable {
    var id: UUID
    var title: String
    var date: Date
    var time: Date
    var endTime: Date
    var repeatRule: RepeatRule
    var iconName: String
    var excludedDays: [Date]
    var planSessionID: UUID?

    var icon: TaskIcon { TaskIcon.named(iconName) }

    init(
        id: UUID = UUID(),
        title: String,
        date: Date,
        time: Date,
        endTime: Date? = nil,
        repeatRule: RepeatRule,
        icon: TaskIcon = .fallback,
        excludedDays: [Date] = [],
        planSessionID: UUID? = nil
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.time = time
        self.endTime = endTime ?? time.addingTimeInterval(3600)
        self.repeatRule = repeatRule
        self.iconName = icon.name
        self.excludedDays = excludedDays
        self.planSessionID = planSessionID
    }

    var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm a"
        return formatter.string(from: time)
    }

    var timeRangeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "h:mm a"
        return "\(formatter.string(from: time)) – \(formatter.string(from: endTime))"
    }

    enum CodingKeys: String, CodingKey {
        case id, title, date, time, endTime, repeatRule
        case iconName = "icon"
        case excludedDays
        case planSessionID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        date = try container.decode(Date.self, forKey: .date)
        time = try container.decode(Date.self, forKey: .time)
        endTime = try container.decodeIfPresent(Date.self, forKey: .endTime) ?? time.addingTimeInterval(3600)
        repeatRule = try container.decode(RepeatRule.self, forKey: .repeatRule)
        let storedIcon = try container.decodeIfPresent(String.self, forKey: .iconName)
        iconName = TaskIcon.named(storedIcon ?? TaskIcon.fallback.name).name
        excludedDays = try container.decodeIfPresent([Date].self, forKey: .excludedDays) ?? []
        planSessionID = try container.decodeIfPresent(UUID.self, forKey: .planSessionID)
    }
}

@Observable
final class TaskStore {
    private(set) var tasks: [TrackTask] = []
    private let fileURL: URL
    private let calendar = Calendar.current

    init() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = folder.appendingPathComponent("tasks.json")
        load()
    }

    func tasks(on day: Date) -> [TrackTask] {
        tasks
            .filter { occurs($0, on: day) }
            .sorted { lhs, rhs in
                timeMinutes(lhs.time) < timeMinutes(rhs.time)
            }
    }

    var recentIcons: [TaskIcon] {
        var seen = Set<String>()
        return tasks.reversed()
            .map(\.icon)
            .filter { seen.insert($0.name).inserted }
            .prefix(6)
            .map { $0 }
    }

    func add(title: String, start: Date, end: Date, repeatRule: RepeatRule, icon: TaskIcon) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        tasks.append(
            TrackTask(
                title: trimmed,
                date: calendar.startOfDay(for: start),
                time: start,
                endTime: end,
                repeatRule: repeatRule,
                icon: icon
            )
        )
        save()
    }

    func update(_ task: TrackTask, title: String, start: Date, end: Date, repeatRule: RepeatRule, icon: TaskIcon) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        tasks[index].title = trimmed
        tasks[index].date = calendar.startOfDay(for: start)
        tasks[index].time = start
        tasks[index].endTime = end
        tasks[index].repeatRule = repeatRule
        tasks[index].iconName = icon.name
        save()
    }

    func delete(_ task: TrackTask) {
        tasks.removeAll { $0.id == task.id }
        save()
    }

    func replacePlanSessions(_ sessions: [PlanSession]) {
        tasks.removeAll { $0.planSessionID != nil }
        let calendar = Calendar.current
        var slotsUsed: [Date: Int] = [:]
        for session in sessions {
            let day = calendar.startOfDay(for: session.date)
            let slot = slotsUsed[day, default: 0]
            slotsUsed[day] = slot + 1
            let hour = [7, 18, 12][min(slot, 2)]
            let start: Date
            if let minutes = session.startMinutes {
                start = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: session.date) ?? session.date
            } else {
                start = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: session.date) ?? session.date
            }
            let minutes = session.kind == .rest ? 20 : max(session.durationMinutes, 20)
            let end = start.addingTimeInterval(TimeInterval(minutes * 60))
            let icon: TaskIcon
            switch session.kind {
            case .run, .hybrid: icon = .named("figure.run")
            case .gym: icon = .named("dumbbell.fill")
            case .recovery, .rest: icon = .named("figure.walk")
            }
            tasks.append(
                TrackTask(
                    title: session.title,
                    date: calendar.startOfDay(for: session.date),
                    time: start,
                    endTime: end,
                    repeatRule: .never,
                    icon: icon,
                    planSessionID: session.id
                )
            )
        }
        save()
    }

    func delete(_ task: TrackTask, on day: Date, allOccurrences: Bool) {
        if allOccurrences || task.repeatRule == .never {
            delete(task)
            return
        }
        guard let index = tasks.firstIndex(where: { $0.id == task.id }) else { return }
        let target = calendar.startOfDay(for: day)
        if !tasks[index].excludedDays.contains(where: { calendar.isDate($0, inSameDayAs: target) }) {
            tasks[index].excludedDays.append(target)
        }
        save()
    }

    private func occurs(_ task: TrackTask, on day: Date) -> Bool {
        let start = calendar.startOfDay(for: task.date)
        let target = calendar.startOfDay(for: day)
        guard target >= start else { return false }
        if task.excludedDays.contains(where: { calendar.isDate($0, inSameDayAs: target) }) {
            return false
        }

        switch task.repeatRule {
        case .never:
            return calendar.isDate(task.date, inSameDayAs: day)
        case .daily:
            return true
        case .weekly:
            return calendar.component(.weekday, from: task.date) == calendar.component(.weekday, from: day)
        case .monthly:
            return calendar.component(.day, from: task.date) == calendar.component(.day, from: day)
        case .yearly:
            return calendar.component(.month, from: task.date) == calendar.component(.month, from: day)
                && calendar.component(.day, from: task.date) == calendar.component(.day, from: day)
        }
    }

    private func timeMinutes(_ date: Date) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        tasks = (try? JSONDecoder().decode([TrackTask].self, from: data)) ?? []
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(tasks) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
