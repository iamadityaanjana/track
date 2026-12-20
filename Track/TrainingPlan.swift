import Foundation

enum SessionKind: String, Codable {
    case run
    case gym
    case hybrid
    case recovery
    case rest
}

struct PlanExercise: Codable, Equatable, Identifiable {
    var name: String
    var sets: Int
    var reps: String
    var restSeconds: Int

    var id: String { "\(name)-\(sets)-\(reps)-\(restSeconds)" }
}

struct PlanSession: Codable, Equatable, Identifiable {
    var id: UUID
    var date: Date
    var kind: SessionKind
    var title: String
    var purpose: String
    var why: String
    var intensity: String
    var durationMinutes: Int
    var distanceKm: Double?
    var pace: String?
    var warmup: String
    var cooldown: String
    var exercises: [PlanExercise]

    init(
        id: UUID = UUID(),
        date: Date,
        kind: SessionKind,
        title: String,
        purpose: String,
        why: String,
        intensity: String,
        durationMinutes: Int,
        distanceKm: Double? = nil,
        pace: String? = nil,
        warmup: String = "",
        cooldown: String = "",
        exercises: [PlanExercise] = []
    ) {
        self.id = id
        self.date = date
        self.kind = kind
        self.title = title
        self.purpose = purpose
        self.why = why
        self.intensity = intensity
        self.durationMinutes = durationMinutes
        self.distanceKm = distanceKm
        self.pace = pace
        self.warmup = warmup
        self.cooldown = cooldown
        self.exercises = exercises
    }
}

struct TrainingPlan: Codable, Equatable {
    var createdAt: Date
    var startDate: Date
    var endDate: Date
    var summary: String
    var sessions: [PlanSession]

    func sessions(on day: Date, calendar: Calendar = .current) -> [PlanSession] {
        sessions.filter { calendar.isDate($0.date, inSameDayAs: day) }
    }
}

struct GeneratedWeek: Codable {
    var summary: String?
    var days: [GeneratedDay]
}

struct GeneratedDay: Codable {
    var date: String
    var kind: String
    var title: String
    var purpose: String
    var why: String
    var intensity: String
    var durationMinutes: Int
    var distanceKm: Double?
    var pace: String?
    var warmup: String?
    var cooldown: String?
    var exercises: [GeneratedExercise]?
    var sessions: [GeneratedDay]?

    enum CodingKeys: String, CodingKey {
        case date, kind, title, purpose, why, intensity, durationMinutes, distanceKm, pace, warmup, cooldown, exercises, sessions
    }

    var activities: [GeneratedDay] {
        guard let sessions, !sessions.isEmpty else { return [self] }
        return sessions.map { session in
            var copy = session
            if copy.date.isEmpty { copy.date = date }
            return copy
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        date = try container.decodeIfPresent(String.self, forKey: .date) ?? ""
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? "rest"
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? "Session"
        purpose = try container.decodeIfPresent(String.self, forKey: .purpose) ?? title
        why = try container.decodeIfPresent(String.self, forKey: .why) ?? ""
        intensity = try container.decodeIfPresent(String.self, forKey: .intensity) ?? "easy"
        durationMinutes = Self.int(container, .durationMinutes) ?? 0
        distanceKm = Self.double(container, .distanceKm)
        pace = try container.decodeIfPresent(String.self, forKey: .pace)
        warmup = try container.decodeIfPresent(String.self, forKey: .warmup)
        cooldown = try container.decodeIfPresent(String.self, forKey: .cooldown)
        exercises = try container.decodeIfPresent([GeneratedExercise].self, forKey: .exercises)
        sessions = try? container.decodeIfPresent([GeneratedDay].self, forKey: .sessions)
    }

    private static func int(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Int? {
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return value }
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) { return Int(value) }
        if let value = try? container.decodeIfPresent(String.self, forKey: key) { return Int(value) }
        return nil
    }

    private static func double(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) { return value }
        if let value = try? container.decodeIfPresent(Int.self, forKey: key) { return Double(value) }
        if let value = try? container.decodeIfPresent(String.self, forKey: key) { return Double(value) }
        return nil
    }
}

struct GeneratedExercise: Codable {
    var name: String
    var sets: Int
    var reps: String
    var restSeconds: Int

    enum CodingKeys: String, CodingKey {
        case name, sets, reps, restSeconds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? "Exercise"
        if let value = try? container.decodeIfPresent(Int.self, forKey: .sets) {
            sets = value
        } else if let value = try? container.decodeIfPresent(String.self, forKey: .sets) {
            sets = Int(value) ?? 3
        } else {
            sets = 3
        }
        if let value = try? container.decodeIfPresent(String.self, forKey: .reps) {
            reps = value
        } else if let value = try? container.decodeIfPresent(Int.self, forKey: .reps) {
            reps = "\(value)"
        } else {
            reps = "8"
        }
        if let value = try? container.decodeIfPresent(Int.self, forKey: .restSeconds) {
            restSeconds = value
        } else if let value = try? container.decodeIfPresent(String.self, forKey: .restSeconds) {
            restSeconds = Int(value) ?? 60
        } else {
            restSeconds = 60
        }
    }
}
