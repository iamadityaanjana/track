import Foundation
import HealthKit

struct HealthWorkout: Identifiable, Equatable {
    var id: UUID
    var start: Date
    var minutes: Int
    var km: Double?
    var kcal: Double?
    var averageHR: Double?
    var isRun: Bool
    var name: String

    var paceText: String? {
        guard let km, km > 0.5 else { return nil }
        let seconds = Int(Double(minutes * 60) / km)
        return "\(seconds / 60):\(String(format: "%02d", seconds % 60))/km"
    }
}

@Observable
final class HealthStore {
    var isAvailable = HKHealthStore.isHealthDataAvailable()
    var authorized = UserDefaults.standard.bool(forKey: "health.authorized")
    var isLoading = false
    var errorMessage: String?

    var workouts: [HealthWorkout] = []
    var restingHR: Double?
    var hrv: Double?
    var vo2Max: Double?
    var sleepHours: Double?
    var stepsToday: Double?
    var activeKcalToday: Double?
    var lastSync: Date?

    private let store = HKHealthStore()
    private let calendar = Calendar.current

    private var readTypes: Set<HKObjectType> {
        var types: Set<HKObjectType> = [HKObjectType.workoutType()]
        let quantities: [HKQuantityTypeIdentifier] = [
            .heartRate, .restingHeartRate, .heartRateVariabilitySDNN, .vo2Max,
            .stepCount, .activeEnergyBurned, .distanceWalkingRunning, .bodyMass,
        ]
        for identifier in quantities {
            if let type = HKQuantityType.quantityType(forIdentifier: identifier) { types.insert(type) }
        }
        if let sleep = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(sleep) }
        return types
    }

    func connect() async {
        guard isAvailable else {
            errorMessage = "Health data is not available on this device."
            return
        }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            authorized = true
            UserDefaults.standard.set(true, forKey: "health.authorized")
            await refresh()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func refresh() async {
        guard authorized, isAvailable else { return }
        isLoading = true
        defer { isLoading = false }
        let since = calendar.date(byAdding: .day, value: -90, to: Date()) ?? Date()
        workouts = await fetchWorkouts(since: since)
        restingHR = await latest(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()))
        hrv = await latest(.heartRateVariabilitySDNN, unit: .secondUnit(with: .milli))
        vo2Max = await latest(.vo2Max, unit: HKUnit(from: "ml/kg*min"))
        sleepHours = await lastNightSleep()
        stepsToday = await todaySum(.stepCount, unit: .count())
        activeKcalToday = await todaySum(.activeEnergyBurned, unit: .kilocalorie())
        lastSync = Date()
    }

    var runs: [HealthWorkout] { workouts.filter(\.isRun) }

    /// Best recent run effort usable for race prediction: longest run in the last 60 days with a pace.
    var bestRecentEffort: HealthWorkout? {
        let cutoff = calendar.date(byAdding: .day, value: -60, to: Date()) ?? Date()
        return runs.filter { $0.start >= cutoff && ($0.km ?? 0) >= 3 }.max { ($0.km ?? 0) < ($1.km ?? 0) }
    }

    func weeklyRunKm(weeks: Int = 8) -> [(start: Date, km: Double)] {
        let thisWeek = ScheduleEngine.weekStart(Date())
        return (0..<weeks).reversed().map { back in
            let start = calendar.date(byAdding: .weekOfYear, value: -back, to: thisWeek) ?? thisWeek
            let end = calendar.date(byAdding: .day, value: 7, to: start) ?? start
            let km = runs.filter { $0.start >= start && $0.start < end }.compactMap(\.km).reduce(0, +)
            return (start, km)
        }
    }

    private func fetchWorkouts(since: Date) async -> [HealthWorkout] {
        let predicate = HKQuery.predicateForSamples(withStart: since, end: nil)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        let samples: [HKWorkout] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: .workoutType(), predicate: predicate, limit: 300, sortDescriptors: [sort]) { _, results, _ in
                continuation.resume(returning: (results as? [HKWorkout]) ?? [])
            }
            store.execute(query)
        }
        let hrUnit = HKUnit.count().unitDivided(by: .minute())
        return samples.map { workout in
            let km = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
                ?? workout.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()?.doubleValue(for: .meterUnit(with: .kilo))
            let kcal = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            let hr = workout.statistics(for: HKQuantityType(.heartRate))?.averageQuantity()?.doubleValue(for: hrUnit)
            return HealthWorkout(
                id: workout.uuid,
                start: workout.startDate,
                minutes: Int(workout.duration / 60),
                km: km,
                kcal: kcal,
                averageHR: hr,
                isRun: workout.workoutActivityType == .running,
                name: Self.name(workout.workoutActivityType)
            )
        }
    }

    private func latest(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        return await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: nil, limit: 1, sortDescriptors: [sort]) { _, results, _ in
                let value = (results?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
                continuation.resume(returning: value)
            }
            store.execute(query)
        }
    }

    private func todaySum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard let type = HKQuantityType.quantityType(forIdentifier: identifier) else { return nil }
        let predicate = HKQuery.predicateForSamples(withStart: calendar.startOfDay(for: Date()), end: nil)
        return await withCheckedContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: type, quantitySamplePredicate: predicate, options: .cumulativeSum) { _, stats, _ in
                continuation.resume(returning: stats?.sumQuantity()?.doubleValue(for: unit))
            }
            store.execute(query)
        }
    }

    private func lastNightSleep() async -> Double? {
        guard let type = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) else { return nil }
        let start = calendar.date(byAdding: .hour, value: -18, to: calendar.startOfDay(for: Date())) ?? Date()
        let predicate = HKQuery.predicateForSamples(withStart: start, end: nil)
        let samples: [HKCategorySample] = await withCheckedContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, results, _ in
                continuation.resume(returning: (results as? [HKCategorySample]) ?? [])
            }
            store.execute(query)
        }
        let asleep = samples.filter { HKCategoryValueSleepAnalysis(rawValue: $0.value).map { $0 != .awake && $0 != .inBed } ?? false }
        guard !asleep.isEmpty else { return nil }
        return asleep.reduce(0) { $0 + $1.endDate.timeIntervalSince($1.startDate) } / 3600
    }

    private static func name(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .running: "Run"
        case .walking: "Walk"
        case .cycling: "Ride"
        case .traditionalStrengthTraining, .functionalStrengthTraining: "Strength"
        case .highIntensityIntervalTraining: "HIIT"
        case .yoga: "Yoga"
        case .swimming: "Swim"
        case .hiking: "Hike"
        default: "Workout"
        }
    }
}
