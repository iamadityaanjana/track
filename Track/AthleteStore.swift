import Foundation
import SwiftUI

enum FitnessGoal: String, Codable, CaseIterable, Identifiable {
    case halfMarathon
    case tenK
    case fiveK
    case muscleBuilding
    case generalFitness

    var id: String { rawValue }

    var title: String {
        switch self {
        case .halfMarathon: "Half marathon"
        case .tenK: "10K"
        case .fiveK: "5K"
        case .muscleBuilding: "Muscle building"
        case .generalFitness: "General fitness"
        }
    }

    var subtitle: String {
        switch self {
        case .halfMarathon: "21.1 km race"
        case .tenK: "10 km race"
        case .fiveK: "5 km race"
        case .muscleBuilding: "Strength and size"
        case .generalFitness: "Stay consistent"
        }
    }

    var iconName: String {
        switch self {
        case .halfMarathon, .tenK, .fiveK: "person-simple-run"
        case .muscleBuilding: "barbell"
        case .generalFitness: "heartbeat"
        }
    }

    var isRace: Bool {
        switch self {
        case .halfMarathon, .tenK, .fiveK: true
        case .muscleBuilding, .generalFitness: false
        }
    }

    var raceDistanceKm: Double? {
        switch self {
        case .halfMarathon: 21.1
        case .tenK: 10
        case .fiveK: 5
        case .muscleBuilding, .generalFitness: nil
        }
    }

    var performancePrompt: String {
        switch self {
        case .halfMarathon: "Target finish, e.g. 1:45:00"
        case .tenK: "Target finish, e.g. 48:00"
        case .fiveK: "Target finish, e.g. 24:30"
        case .muscleBuilding: "Target, e.g. squat 100 kg"
        case .generalFitness: "Target, e.g. train 4 days a week"
        }
    }
}

enum TrainingExperience: String, Codable, CaseIterable, Identifiable {
    case new
    case occasional
    case regular
    case competitive

    var id: String { rawValue }

    var title: String {
        switch self {
        case .new: "New"
        case .occasional: "Occasional"
        case .regular: "Regular"
        case .competitive: "Competitive"
        }
    }
}

enum GymEquipment: String, Codable, CaseIterable, Identifiable {
    case bodyweight
    case dumbbells
    case barbell
    case bench
    case pullUpBar
    case kettlebells
    case bands
    case machines
    case fullGym

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bodyweight: "Bodyweight"
        case .dumbbells: "Dumbbells"
        case .barbell: "Barbell"
        case .bench: "Bench"
        case .pullUpBar: "Pull-up bar"
        case .kettlebells: "Kettlebells"
        case .bands: "Bands"
        case .machines: "Machines"
        case .fullGym: "Full gym"
        }
    }
}

struct GoalTarget: Codable, Equatable, Identifiable {
    var goal: FitnessGoal
    var targetDate: Date
    var performance: String

    var id: String { goal.rawValue }
}

struct RacePB: Codable, Equatable, Identifiable {
    var goal: FitnessGoal
    var time: String

    var id: String { goal.rawValue }
}

struct AthleteProfile: Codable, Equatable {
    var completedOnboarding = false
    var onboardingVersion: Int? = nil
    var goals: [FitnessGoal] = []
    var targets: [GoalTarget] = []
    var weeklyAvailability = 4
    var runDaysPerWeek: Int?
    var gymDaysPerWeek: Int?
    var preferredWeekdays: [Int] = []
    var runningExperience: TrainingExperience?
    var currentPaceSecondsPerKm: Int?
    var recentPBs: [RacePB] = []
    var gymExperience: TrainingExperience?
    var equipment: [GymEquipment] = []
    var sessionDurationMinutes = 60
    var restWeekdays: [Int] = []
    var injuries = ""
    var avoidExercises = ""

    var needsRunning: Bool {
        goals.contains(where: \.isRace)
    }

    var needsGym: Bool {
        false
    }
}

@Observable
final class AthleteStore {
    private(set) var profile = AthleteProfile()
    private let fileURL: URL

    var needsOnboarding: Bool { (profile.onboardingVersion ?? 0) < 6 }

    init() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        fileURL = folder.appendingPathComponent("athlete.json")
        load()
    }

    func update(_ mutate: (inout AthleteProfile) -> Void) {
        mutate(&profile)
        save()
    }

    func complete(_ profile: AthleteProfile) {
        var saved = profile
        saved.completedOnboarding = true
        saved.onboardingVersion = 6
        self.profile = saved
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        profile = (try? JSONDecoder().decode(AthleteProfile.self, from: data)) ?? AthleteProfile()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

enum Weekday {
    static let ordered: [(id: Int, short: String, label: String)] = [
        (2, "Mon", "Monday"),
        (3, "Tue", "Tuesday"),
        (4, "Wed", "Wednesday"),
        (5, "Thu", "Thursday"),
        (6, "Fri", "Friday"),
        (7, "Sat", "Saturday"),
        (1, "Sun", "Sunday"),
    ]

    static func short(_ id: Int) -> String {
        ordered.first { $0.id == id }?.short ?? ""
    }
}
