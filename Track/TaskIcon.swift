import SwiftUI

struct TaskIcon: Hashable, Identifiable {
    let name: String
    let color: Color

    var id: String { name }
    var label: String {
        name.replacingOccurrences(of: ".", with: " ")
            .replacingOccurrences(of: "-", with: " ")
    }

    static let fallback = TaskIcon(name: "circle.fill", color: Palette.red)

    static func named(_ name: String) -> TaskIcon {
        let resolved = legacyNames[name] ?? name
        return lookup[resolved] ?? TaskIcon(name: resolved, color: Palette.blue)
    }

    static var all: [TaskIcon] { sections.flatMap(\.icons) }

    static let sections: [IconSection] = [
        IconSection(title: "Workout & Gym", color: Palette.orange, names: [
            "dumbbell.fill", "figure.run", "figure.walk", "figure.outdoor.cycle",
            "figure.pool.swim", "figure.mind.and.body", "figure.hiking", "figure.skiing.downhill",
            "bicycle", "shoeprints.fill", "figure.boxing", "timer", "heart.fill", "flame.fill", "mountain.2.fill",
        ]),
        IconSection(title: "Sports", color: Palette.green, names: [
            "soccerball", "basketball.fill", "tennisball.fill", "volleyball.fill", "football.fill", "baseball.fill",
        ]),
        IconSection(title: "Health & Food", color: Palette.pink, names: [
            "drop.fill", "fork.knife", "carrot.fill", "apple.logo", "cup.and.saucer.fill", "pills.fill", "bed.double.fill", "moon.fill",
        ]),
        IconSection(title: "Work & Study", color: Palette.teal, names: [
            "briefcase.fill", "laptopcomputer", "chevron.left.forwardslash.chevron.right", "calendar", "book.fill", "graduationcap.fill", "pencil",
        ]),
        IconSection(title: "People", color: Palette.yellow, names: [
            "phone.fill", "message.fill", "envelope.fill", "person.2.fill", "gift.fill", "heart.fill",
        ]),
        IconSection(title: "Life", color: Palette.blue, names: [
            "house.fill", "cart.fill", "banknote.fill", "airplane", "car.fill", "tram.fill", "dog.fill", "leaf.fill", "sun.max.fill", "alarm.fill",
        ]),
        IconSection(title: "Fun", color: Palette.purple, names: [
            "music.note", "gamecontroller.fill", "film.fill", "paintbrush.fill", "camera.fill", "star.fill", "bolt.fill",
        ]),
        IconSection(title: "Other", color: Palette.red, names: ["circle.fill"]),
    ]

    private static let lookup: [String: TaskIcon] = Dictionary(
        all.map { ($0.name, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    private static let legacyNames: [String: String] = [
        "barbell": "dumbbell.fill",
        "dumbbell.fill": "dumbbell.fill",
        "person-simple-run": "figure.run",
        "person-simple-walk": "figure.walk",
        "person-simple-bike": "figure.outdoor.cycle",
        "person-simple-swim": "figure.pool.swim",
        "person-simple-tai-chi": "figure.mind.and.body",
        "person-simple-hike": "figure.hiking",
        "person-simple-ski": "figure.skiing.downhill",
        "bicycle": "bicycle",
        "sneaker-move": "shoeprints.fill",
        "boxing-glove": "figure.boxing",
        "timer": "timer",
        "heartbeat": "heart.fill",
        "fire": "flame.fill",
        "mountains": "mountain.2.fill",
        "soccer-ball": "soccerball",
        "basketball": "basketball.fill",
        "tennis-ball": "tennisball.fill",
        "volleyball": "volleyball.fill",
        "football": "football.fill",
        "baseball": "baseball.fill",
        "drop": "drop.fill",
        "bowl-food": "fork.knife",
        "carrot": "carrot.fill",
        "apple-logo": "apple.logo",
        "fork-knife": "fork.knife",
        "coffee": "cup.and.saucer.fill",
        "pill": "pills.fill",
        "bed": "bed.double.fill",
        "moon": "moon.fill",
        "briefcase": "briefcase.fill",
        "briefcase.fill": "briefcase.fill",
        "laptop": "laptopcomputer",
        "code": "chevron.left.forwardslash.chevron.right",
        "calendar-blank": "calendar",
        "book-open": "book.fill",
        "book.fill": "book.fill",
        "graduation-cap": "graduationcap.fill",
        "pencil-simple": "pencil",
        "phone": "phone.fill",
        "phone.fill": "phone.fill",
        "chat-circle": "message.fill",
        "envelope-simple": "envelope.fill",
        "users": "person.2.fill",
        "gift": "gift.fill",
        "heart": "heart.fill",
        "heart.fill": "heart.fill",
        "house": "house.fill",
        "house.fill": "house.fill",
        "shopping-cart": "cart.fill",
        "cart.fill": "cart.fill",
        "money": "banknote.fill",
        "airplane": "airplane",
        "car": "car.fill",
        "train": "tram.fill",
        "dog": "dog.fill",
        "plant": "leaf.fill",
        "sun": "sun.max.fill",
        "alarm": "alarm.fill",
        "music-notes": "music.note",
        "game-controller": "gamecontroller.fill",
        "film-slate": "film.fill",
        "paint-brush": "paintbrush.fill",
        "camera": "camera.fill",
        "star": "star.fill",
        "star.fill": "star.fill",
        "lightning": "bolt.fill",
        "bolt.fill": "bolt.fill",
        "circle": "circle.fill",
        "circle.fill": "circle.fill",
        "chevron.up": "heart.fill",
    ]
}

struct IconSection: Identifiable {
    let title: String
    let icons: [TaskIcon]

    var id: String { title }

    init(title: String, color: Color, names: [String]) {
        self.title = title
        self.icons = names.map { TaskIcon(name: $0, color: color) }
    }

    init(title: String, icons: [TaskIcon]) {
        self.title = title
        self.icons = icons
    }
}

enum TaskMoment {
    case past
    case current
    case upcoming

    var cardColor: Color {
        switch self {
        case .past: Color(red: 1.0, green: 0.90, blue: 0.90)
        case .current: Color(red: 0.86, green: 0.96, blue: 0.88)
        case .upcoming: Color(red: 0.88, green: 0.95, blue: 1.0)
        }
    }
}

enum DayPeriod: String, CaseIterable, Identifiable {
    case morning
    case afternoon
    case evening

    var id: String { rawValue }

    var title: String {
        switch self {
        case .morning: "Morning"
        case .afternoon: "Afternoon"
        case .evening: "Evening"
        }
    }

    static func of(_ date: Date) -> DayPeriod {
        let hour = Calendar.current.component(.hour, from: date)
        if hour < 12 { return .morning }
        if hour < 17 { return .afternoon }
        return .evening
    }
}

extension TrackTask {
    func start(on day: Date) -> Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    func end(on day: Date) -> Date {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute], from: endTime)
        let end = calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
        return end <= start(on: day) ? end.addingTimeInterval(24 * 3600) : end
    }

    func moment(on day: Date, now: Date = Date()) -> TaskMoment {
        let calendar = Calendar.current
        let startOfDay = calendar.startOfDay(for: day)
        let today = calendar.startOfDay(for: now)
        if startOfDay < today { return .past }
        if startOfDay > today { return .upcoming }
        if now >= end(on: day) { return .past }
        if now >= start(on: day) { return .current }
        return .upcoming
    }

    func plannedText(on day: Date) -> String {
        "Planned at \(start(on: day).formatted(date: .omitted, time: .shortened))"
    }
}

private enum Palette {
    static let orange = Color(red: 0.96, green: 0.62, blue: 0.18)
    static let green = Color(red: 0.35, green: 0.84, blue: 0.39)
    static let pink = Color(red: 0.95, green: 0.4, blue: 0.5)
    static let teal = Color(red: 0.35, green: 0.78, blue: 0.78)
    static let yellow = Color(red: 0.98, green: 0.82, blue: 0.22)
    static let blue = Color(red: 0.45, green: 0.72, blue: 0.98)
    static let purple = Color(red: 0.72, green: 0.55, blue: 0.98)
    static let red = Color(red: 0.93, green: 0.28, blue: 0.28)
}

struct PhosphorImage: View {
    let icon: TaskIcon
    var size: CGFloat = 16
    var tinted = true
    var tint: Color? = nil

    var body: some View {
        Image(systemName: icon.name)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(tint ?? (tinted ? icon.color : Color.primary))
            .frame(width: size + 2, height: size + 2)
    }
}
