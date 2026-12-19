import SwiftUI

struct TaskIcon: Hashable, Identifiable {
    let name: String
    let color: Color

    var id: String { name }
    var label: String { name.replacingOccurrences(of: "-", with: " ") }

    static let fallback = TaskIcon(name: "circle", color: Palette.red)

    static func named(_ name: String) -> TaskIcon {
        lookup[legacyNames[name] ?? name] ?? fallback
    }

    static var all: [TaskIcon] { sections.flatMap(\.icons) }

    static let sections: [IconSection] = [
        IconSection(title: "Workout & Gym", color: Palette.orange, names: [
            "barbell", "person-simple-run", "person-simple-walk", "person-simple-bike",
            "person-simple-swim", "person-simple-tai-chi", "person-simple-hike", "person-simple-ski",
            "bicycle", "sneaker-move", "boxing-glove", "timer", "heartbeat", "fire", "mountains",
        ]),
        IconSection(title: "Sports", color: Palette.green, names: [
            "soccer-ball", "basketball", "tennis-ball", "volleyball", "football", "baseball",
        ]),
        IconSection(title: "Health & Food", color: Palette.pink, names: [
            "drop", "bowl-food", "carrot", "apple-logo", "fork-knife", "coffee", "pill", "bed", "moon",
        ]),
        IconSection(title: "Work & Study", color: Palette.teal, names: [
            "briefcase", "laptop", "code", "calendar-blank", "book-open", "graduation-cap", "pencil-simple",
        ]),
        IconSection(title: "People", color: Palette.yellow, names: [
            "phone", "chat-circle", "envelope-simple", "users", "gift", "heart",
        ]),
        IconSection(title: "Life", color: Palette.blue, names: [
            "house", "shopping-cart", "money", "airplane", "car", "train", "dog", "plant", "sun", "alarm",
        ]),
        IconSection(title: "Fun", color: Palette.purple, names: [
            "music-notes", "game-controller", "film-slate", "paint-brush", "camera", "star", "lightning",
        ]),
        IconSection(title: "Other", color: Palette.red, names: ["circle"]),
    ]

    private static let lookup: [String: TaskIcon] = Dictionary(
        all.map { ($0.name, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    private static let legacyNames: [String: String] = [
        "dumbbell.fill": "barbell",
        "briefcase.fill": "briefcase",
        "phone.fill": "phone",
        "chevron.up": "heartbeat",
        "circle.fill": "circle",
        "heart.fill": "heart",
        "cart.fill": "shopping-cart",
        "book.fill": "book-open",
        "airplane": "airplane",
        "house.fill": "house",
        "star.fill": "star",
        "bolt.fill": "lightning",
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

    var body: some View {
        Image("ph-\(icon.name)")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(tinted ? icon.color : .white)
    }
}
