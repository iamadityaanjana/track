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
    var repeatRule: RepeatRule
    var iconName: String

    var icon: TaskIcon { TaskIcon.named(iconName) }

    init(
        id: UUID = UUID(),
        title: String,
        date: Date,
        time: Date,
        repeatRule: RepeatRule,
        icon: TaskIcon = .fallback
    ) {
        self.id = id
        self.title = title
        self.date = date
        self.time = time
        self.repeatRule = repeatRule
        self.iconName = icon.name
    }

    var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm a"
        return formatter.string(from: time)
    }

    enum CodingKeys: String, CodingKey {
        case id, title, date, time, repeatRule
        case iconName = "icon"
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        date = try container.decode(Date.self, forKey: .date)
        time = try container.decode(Date.self, forKey: .time)
        repeatRule = try container.decode(RepeatRule.self, forKey: .repeatRule)
        let storedIcon = try container.decodeIfPresent(String.self, forKey: .iconName)
        iconName = TaskIcon.named(storedIcon ?? TaskIcon.fallback.name).name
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

    func add(title: String, day: Date, time: Date, repeatRule: RepeatRule, icon: TaskIcon) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        tasks.append(
            TrackTask(
                title: trimmed,
                date: calendar.startOfDay(for: day),
                time: time,
                repeatRule: repeatRule,
                icon: icon
            )
        )
        save()
    }

    func delete(_ task: TrackTask) {
        tasks.removeAll { $0.id == task.id }
        save()
    }

    private func occurs(_ task: TrackTask, on day: Date) -> Bool {
        let start = calendar.startOfDay(for: task.date)
        let target = calendar.startOfDay(for: day)
        guard target >= start else { return false }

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
