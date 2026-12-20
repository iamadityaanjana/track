import SwiftUI

struct ProgressDashboard: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PlanStore.self) private var planStore
    @Environment(ActivityStore.self) private var activity
    @Environment(HealthStore.self) private var health
    @Environment(AthleteStore.self) private var athlete
    @Environment(TaskStore.self) private var taskStore

    @State private var showingCheckIn = false
    private let calendar = Calendar.current
    private let ink = Color(red: 0.08, green: 0.16, blue: 0.24)
    private let blue = Color(red: 0.18, green: 0.48, blue: 0.78)

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    countdownCard
                    weekCard
                    mileageCard
                    predictionCard
                    healthCard
                    consistencyCard
                    checkInCard
                    historyCard
                }
                .padding(18)
            }
            .background(Color(white: 0.97))
            .navigationTitle("Progress")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingCheckIn) { CheckInSheet() }
            .task {
                if health.authorized { await health.refresh() }
            }
        }
    }

    private var raceTarget: GoalTarget? {
        athlete.profile.targets.filter { $0.goal.isRace }.min { $0.targetDate < $1.targetDate }
    }

    private var countdownCard: some View {
        card("Goal", icon: "flag.checkered") {
            if let target = raceTarget {
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: target.targetDate).day ?? 0
                HStack(alignment: .firstTextBaseline) {
                    Text("\(max(days, 0))").font(AppFont.bold(40)).foregroundStyle(ink)
                    Text("days to \(target.goal.title)").font(AppFont.medium(15)).foregroundStyle(ink.opacity(0.6))
                }
                Text("\(target.targetDate.formatted(.dateTime.day().month(.wide).year())) · target \(target.performance.isEmpty ? "—" : target.performance)")
                    .font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.5))
                let longest = max(planStore.plan?.sessions.filter { $0.date <= Date() }.compactMap(\.distanceKm).max() ?? 0, health.runs.compactMap(\.km).max() ?? 0)
                if let distance = target.goal.raceDistanceKm {
                    milestone("Longest run \(String(format: "%.1f", longest)) km of \(String(format: "%.0f", distance * 0.9)) km peak", progress: longest / (distance * 0.9))
                }
            } else {
                Text("No race goal set.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            }
        }
    }

    private var weekCard: some View {
        let start = ScheduleEngine.weekStart(Date())
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        let stats = activity.completion(plan: planStore.plan, from: start, to: end)
        let gymPlanned = planStore.plan?.sessions.filter { $0.kind == .gym && $0.date >= start && $0.date <= end } ?? []
        let gymDone = gymPlanned.filter { activity.log(for: $0)?.status == .done }.count
        return card("This week", icon: "checkmark.circle") {
            HStack(spacing: 18) {
                stat("\(stats.done)/\(stats.planned)", "workouts")
                stat("\(gymDone)/\(gymPlanned.count)", "gym")
                stat("\(stats.missed)", "missed")
                stat("\(activity.streak(plan: planStore.plan))", "streak")
            }
            milestone("Planned vs completed", progress: stats.planned == 0 ? 0 : Double(stats.done) / Double(stats.planned))
        }
    }

    private var mileageCard: some View {
        let planned = planStore.plan.map { ScheduleEngine.weeklyKm($0) } ?? []
        let actual = health.weeklyRunKm()
        let maxKm = max(planned.map(\.km).max() ?? 0, actual.map(\.km).max() ?? 0, 1)
        let thisWeek = ScheduleEngine.weekStart(Date())
        let visible = planned.filter { $0.start >= (calendar.date(byAdding: .weekOfYear, value: -4, to: thisWeek) ?? thisWeek) }.prefix(10)
        return card("Mileage", icon: "chart.bar") {
            if visible.isEmpty {
                Text("Generate a plan to see weekly km.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            } else {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(Array(visible), id: \.start) { week in
                        let ran = actual.first { $0.start == week.start }?.km ?? 0
                        VStack(spacing: 3) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 4).fill(blue.opacity(0.25)).frame(height: max(4, 70 * week.km / maxKm))
                                RoundedRectangle(cornerRadius: 4).fill(blue).frame(height: max(ran > 0 ? 4 : 0, 70 * ran / maxKm))
                            }
                            Text(week.start.formatted(.dateTime.day().month(.abbreviated)))
                                .font(AppFont.regular(9)).foregroundStyle(ink.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 90)
                Text("Light bar planned · solid bar run (Apple Health)").font(AppFont.regular(11)).foregroundStyle(ink.opacity(0.45))
            }
            let paces = health.runs.prefix(10).compactMap { run -> String? in
                guard let pace = run.paceText else { return nil }
                return "\(run.start.formatted(.dateTime.day().month(.abbreviated))) \(pace)"
            }
            if !paces.isEmpty {
                Text("Recent pace: " + paces.prefix(5).joined(separator: " · ")).font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.6))
            }
        }
    }

    private var predictionCard: some View {
        card("Prediction", icon: "sparkles") {
            ChatWidgetlessPrediction()
        }
    }

    private var healthCard: some View {
        card("Apple Health", icon: "heart.fill") {
            if !health.isAvailable {
                Text("Health data is not available on this device.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            } else if !health.authorized {
                Text("Connect Apple Health to read workouts, heart rate, HRV, sleep, VO2 max, and steps from your Apple Watch.")
                    .font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.6))
                Button {
                    Task { await health.connect() }
                } label: {
                    Text("Connect Apple Health").font(AppFont.semibold(14)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 40).background(ink, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                HStack(spacing: 16) {
                    stat(health.restingHR.map { "\(Int($0))" } ?? "—", "resting HR")
                    stat(health.hrv.map { "\(Int($0))" } ?? "—", "HRV ms")
                    stat(health.vo2Max.map { String(format: "%.1f", $0) } ?? "—", "VO2 max")
                    stat(health.sleepHours.map { String(format: "%.1fh", $0) } ?? "—", "sleep")
                }
                HStack(spacing: 16) {
                    stat(health.stepsToday.map { "\(Int($0))" } ?? "—", "steps today")
                    stat(health.activeKcalToday.map { "\(Int($0))" } ?? "—", "active kcal")
                    stat("\(health.workouts.count)", "workouts 90d")
                }
                ForEach(health.workouts.prefix(5)) { workout in
                    HStack {
                        Text("\(workout.name) · \(workout.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                            .font(AppFont.medium(13)).foregroundStyle(ink)
                        Spacer()
                        Text("\(workout.minutes) min\(workout.km.map { String(format: " · %.1f km", $0) } ?? "")\(workout.averageHR.map { " · \(Int($0)) bpm" } ?? "")")
                            .font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.5))
                    }
                }
                Button {
                    Task { await health.refresh() }
                } label: {
                    Text(health.isLoading ? "Syncing…" : "Sync now").font(AppFont.semibold(13)).foregroundStyle(blue)
                }
                .buttonStyle(.plain)
            }
            if let error = health.errorMessage {
                Text(error).font(AppFont.regular(12)).foregroundStyle(.red)
            }
        }
    }

    private var consistencyCard: some View {
        let fourWeeksAgo = calendar.date(byAdding: .day, value: -28, to: Date()) ?? Date()
        let stats = activity.completion(plan: planStore.plan, from: fourWeeksAgo, to: Date())
        let gym = planStore.plan?.sessions.filter { $0.kind == .gym && $0.date >= fourWeeksAgo && $0.date <= Date() } ?? []
        let gymDone = gym.filter { activity.log(for: $0)?.status == .done }.count
        return card("Last 4 weeks", icon: "calendar") {
            HStack(spacing: 18) {
                stat("\(stats.done)/\(stats.planned)", "sessions")
                stat("\(gymDone)/\(gym.count)", "gym")
                stat(stats.planned == 0 ? "—" : "\(Int(Double(stats.done) / Double(stats.planned) * 100))%", "consistency")
            }
            let issues = planStore.plan.map { ScheduleEngine.issues(in: $0, profile: athlete.profile) } ?? []
            if issues.isEmpty {
                Label("Schedule checks pass", systemImage: "checkmark.shield").font(AppFont.medium(13)).foregroundStyle(.green)
            } else {
                ForEach(issues.prefix(3), id: \.self) { issue in
                    Label(issue, systemImage: "exclamationmark.triangle").font(AppFont.regular(12)).foregroundStyle(Color(red: 0.7, green: 0.45, blue: 0.1))
                }
            }
            if planStore.canUndo {
                Button {
                    if let version = planStore.undo() {
                        taskStore.replacePlanSessions(version.plan.sessions)
                    }
                } label: {
                    Text("Undo last plan change").font(AppFont.semibold(13)).foregroundStyle(blue)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var checkInCard: some View {
        card("Recovery", icon: "heart.text.square") {
            if let checkIn = activity.checkIn(on: Date()) {
                HStack(spacing: 18) {
                    stat("\(Int(checkIn.readiness * 100))%", "readiness")
                    stat("\(checkIn.energy)/5", "energy")
                    stat("\(checkIn.sleep)/5", "sleep")
                    stat("\(checkIn.soreness)/5", "soreness")
                }
                Text(checkIn.advice).font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.7))
            } else {
                Text("Log energy, sleep, soreness, and stress so the coach can adjust today.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.6))
            }
            Button {
                showingCheckIn = true
            } label: {
                Text(activity.checkIn(on: Date()) == nil ? "Check in" : "Update check-in").font(AppFont.semibold(14)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity).frame(height: 40).background(ink, in: Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    private var historyCard: some View {
        let past = (planStore.plan?.sessions ?? [])
            .filter { $0.kind != .rest && $0.date < calendar.startOfDay(for: Date()) }
            .sorted { $0.date > $1.date }
            .prefix(14)
        return card("History", icon: "clock.arrow.circlepath") {
            if past.isEmpty {
                Text("Past sessions appear here.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            }
            ForEach(Array(past)) { session in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title).font(AppFont.medium(14)).foregroundStyle(ink)
                        Text(session.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                            .font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.5))
                    }
                    Spacer()
                    let status = activity.log(for: session)?.status
                    Button {
                        if status == .done { activity.clear(session) } else { activity.mark(session, status: .done) }
                    } label: {
                        Text(status == .done ? "Done" : status == .skipped ? "Skipped" : "Mark done")
                            .font(AppFont.semibold(12))
                            .foregroundStyle(status == .done ? .white : ink)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(status == .done ? Color.green : Color(white: 0.92), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func card<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(blue)
                Text(title).font(AppFont.semibold(16)).foregroundStyle(ink)
            }
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AppFont.bold(20)).foregroundStyle(ink)
            Text(label).font(AppFont.regular(11)).foregroundStyle(ink.opacity(0.5))
        }
    }

    private func milestone(_ title: String, progress: Double) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.55))
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(white: 0.92))
                    Capsule().fill(blue).frame(width: geo.size.width * min(max(progress, 0), 1))
                }
            }
            .frame(height: 6)
        }
    }
}

private struct ChatWidgetlessPrediction: View {
    @Environment(PlanStore.self) private var planStore
    @Environment(ActivityStore.self) private var activity
    @Environment(HealthStore.self) private var health
    @Environment(AthleteStore.self) private var athlete
    private let ink = Color(red: 0.08, green: 0.16, blue: 0.24)

    var body: some View {
        if let goal = athlete.profile.goals.first(where: \.isRace),
           let prediction = RacePredictor.predict(goal: goal, target: athlete.profile.targets.first(where: { $0.goal == goal }), health: health, plan: planStore.plan, activity: activity, profile: athlete.profile) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(prediction.predictedText).font(AppFont.bold(30)).foregroundStyle(ink)
                Text("predicted \(goal.title)").font(AppFont.medium(13)).foregroundStyle(ink.opacity(0.5))
            }
            if let gap = prediction.gapText {
                Text(gap).font(AppFont.semibold(14)).foregroundStyle(gap.contains("behind") ? Color(red: 0.18, green: 0.48, blue: 0.78) : .green)
            }
            Text("Based on \(prediction.basis) · \(prediction.confidence) confidence").font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.5))
            ForEach(prediction.suggestions.prefix(3), id: \.self) { suggestion in
                Text("• \(suggestion)").font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.75))
            }
        } else {
            Text("Add a recent PB or connect Apple Health to predict your race time.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
        }
    }
}

struct CheckInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ActivityStore.self) private var activity
    @State private var energy = 3
    @State private var sleep = 3
    @State private var soreness = 2
    @State private var stress = 2
    @State private var illness = false
    @State private var note = ""
    private let ink = Color(red: 0.08, green: 0.16, blue: 0.24)

    var body: some View {
        NavigationStack {
            Form {
                Section("How are you today?") {
                    stepper("Energy", $energy)
                    stepper("Sleep quality", $sleep)
                    stepper("Muscle soreness", $soreness)
                    stepper("Stress", $stress)
                    Toggle("Feeling ill or injured", isOn: $illness)
                }
                Section("Note") {
                    TextField("Optional", text: $note)
                }
            }
            .navigationTitle("Check-in")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        activity.save(CheckIn(date: Calendar.current.startOfDay(for: Date()), energy: energy, sleep: sleep, soreness: soreness, stress: stress, illness: illness, note: note))
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if let existing = activity.checkIn(on: Date()) {
                    energy = existing.energy
                    sleep = existing.sleep
                    soreness = existing.soreness
                    stress = existing.stress
                    illness = existing.illness
                    note = existing.note
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func stepper(_ title: String, _ value: Binding<Int>) -> some View {
        Stepper("\(title): \(value.wrappedValue)/5", value: value, in: 1...5)
    }
}