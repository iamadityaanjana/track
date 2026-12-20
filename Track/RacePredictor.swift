import Foundation

struct RacePrediction {
    var goal: FitnessGoal
    var distanceKm: Double
    var predictedSeconds: Int
    var targetSeconds: Int?
    var basis: String
    var confidence: String
    var suggestions: [String]

    var predictedText: String { RacePredictor.timeText(predictedSeconds) }
    var targetText: String? { targetSeconds.map(RacePredictor.timeText) }

    var gapText: String? {
        guard let targetSeconds else { return nil }
        let gap = predictedSeconds - targetSeconds
        if abs(gap) < 30 { return "On target" }
        return gap > 0 ? "\(RacePredictor.timeText(gap)) behind target" : "\(RacePredictor.timeText(-gap)) ahead of target"
    }
}

enum RacePredictor {
    /// Riegel: T2 = T1 × (D2/D1)^1.06, adjusted for recent training consistency and readiness.
    static func predict(
        goal: FitnessGoal,
        target: GoalTarget?,
        health: HealthStore,
        plan: TrainingPlan?,
        activity: ActivityStore,
        profile: AthleteProfile
    ) -> RacePrediction? {
        guard let distance = goal.raceDistanceKm else { return nil }

        var baseSeconds: Double?
        var baseDistance: Double?
        var basis = ""

        if let effort = health.bestRecentEffort, let km = effort.km {
            baseSeconds = Double(effort.minutes * 60)
            baseDistance = km
            basis = "\(String(format: "%.1f", km)) km run on \(effort.start.formatted(.dateTime.day().month(.abbreviated))) in \(effort.minutes) min"
        } else if let pb = profile.recentPBs.first(where: { $0.goal == goal }) ?? profile.recentPBs.first,
                  let seconds = seconds(from: pb.time), let pbDistance = pb.goal.raceDistanceKm {
            baseSeconds = Double(seconds)
            baseDistance = pbDistance
            basis = "\(pb.goal.title) PB \(pb.time)"
        } else if let pace = profile.currentPaceSecondsPerKm {
            baseSeconds = Double(pace * 5)
            baseDistance = 5
            basis = "your stated easy pace"
        }
        guard var seconds = baseSeconds, let from = baseDistance else { return nil }

        seconds *= pow(distance / from, 1.06)

        var suggestions: [String] = []
        var confidence = health.bestRecentEffort != nil ? "medium" : "low"

        if let plan {
            let fourWeeksAgo = Calendar.current.date(byAdding: .day, value: -28, to: Date()) ?? Date()
            let stats = activity.completion(plan: plan, from: fourWeeksAgo, to: Date())
            if stats.planned > 0 {
                let rate = Double(stats.done) / Double(stats.planned)
                if rate < 0.6 {
                    seconds *= 1.04
                    suggestions.append("Only \(stats.done) of \(stats.planned) planned sessions were logged in the last 4 weeks. Consistency is the biggest lever.")
                } else if rate > 0.85 {
                    confidence = health.bestRecentEffort != nil ? "high" : "medium"
                }
            }
            let longest = plan.sessions.filter { $0.date <= Date() }.compactMap(\.distanceKm).max() ?? 0
            let actualLongest = health.runs.compactMap(\.km).max() ?? 0
            let peak = max(longest, actualLongest)
            if peak < distance * 0.75 {
                suggestions.append("Your longest run so far is \(String(format: "%.1f", peak)) km. Build the long run toward \(String(format: "%.0f", distance * 0.9)) km before race day.")
            }
        }

        if let vo2 = health.vo2Max {
            let vo2Pace = 210 / max(vo2, 20) * 60
            let predictedPace = seconds / distance
            if predictedPace < vo2Pace * 0.92 {
                suggestions.append("VO2 max \(String(format: "%.1f", vo2)) suggests the predicted pace is optimistic. Add one interval session a week.")
            }
        } else {
            suggestions.append("Connect Apple Health so predictions use your real runs, heart rate, and VO2 max.")
        }

        if let sleep = health.sleepHours, sleep < 6 {
            suggestions.append("You slept \(String(format: "%.1f", sleep)) h last night. Race predictions assume normal recovery.")
        }

        let targetSeconds = target.flatMap { Self.seconds(from: $0.performance) }
        if let targetSeconds, Int(seconds) > targetSeconds {
            let neededPace = targetSeconds / Int(distance)
            suggestions.append("Target pace is \(neededPace / 60):\(String(format: "%02d", neededPace % 60))/km. Add tempo work at that pace once a week.")
        }

        return RacePrediction(
            goal: goal,
            distanceKm: distance,
            predictedSeconds: Int(seconds.rounded()),
            targetSeconds: targetSeconds,
            basis: basis,
            confidence: confidence,
            suggestions: suggestions
        )
    }

    static func seconds(from text: String) -> Int? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":").compactMap { Int($0) }
        switch parts.count {
        case 3: return parts[0] * 3600 + parts[1] * 60 + parts[2]
        case 2: return parts[0] * 60 + parts[1]
        default: return nil
        }
    }

    static func timeText(_ seconds: Int) -> String {
        let h = seconds / 3600
        let m = (seconds % 3600) / 60
        let s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
