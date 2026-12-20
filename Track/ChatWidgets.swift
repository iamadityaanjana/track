import SwiftUI

struct ChatWidgetView: View {
    let widget: ChatWidget
    var coach: PlanCoach

    @Environment(PlanStore.self) private var planStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(ActivityStore.self) private var activity
    @Environment(HealthStore.self) private var health
    @Environment(AthleteStore.self) private var athlete

    private let ink = Color(red: 0.08, green: 0.16, blue: 0.24)
    private let blue = Color(red: 0.18, green: 0.48, blue: 0.78)

    var body: some View {
        Group {
            switch widget {
            case .day(let date): dayCard(date)
            case .week(let start): weekCard(start)
            case .preview(let preview): previewCard(preview)
            case .stats: statsCard
            case .prediction: predictionCard
            case .checkIn: checkInCard
            case .health: healthCard
            case .deleteConfirm(let card): deleteCard(card)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
    }

    private func dayCard(_ date: Date) -> some View {
        let sessions = planStore.plan?.sessions(on: date) ?? []
        return VStack(alignment: .leading, spacing: 10) {
            header(date.formatted(.dateTime.weekday(.wide).day().month(.wide)), icon: "calendar")
            if sessions.isEmpty {
                Text("Nothing planned").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            }
            ForEach(sessions) { session in
                sessionRow(session)
            }
        }
    }

    private func weekCard(_ start: Date) -> some View {
        let calendar = Calendar.current
        return VStack(alignment: .leading, spacing: 8) {
            header("Week of \(start.formatted(.dateTime.day().month(.abbreviated)))", icon: "calendar.badge.clock")
            ForEach(0..<7, id: \.self) { offset in
                let day = calendar.date(byAdding: .day, value: offset, to: start) ?? start
                let sessions = planStore.plan?.sessions(on: day) ?? []
                HStack(alignment: .top, spacing: 10) {
                    Text(day.formatted(.dateTime.weekday(.abbreviated)))
                        .font(AppFont.semibold(13))
                        .foregroundStyle(calendar.isDateInToday(day) ? blue : ink.opacity(0.55))
                        .frame(width: 36, alignment: .leading)
                    Text(ScheduleEngine.summary(sessions))
                        .font(AppFont.regular(14))
                        .foregroundStyle(ink)
                    Spacer(minLength: 0)
                    if sessions.contains(where: { activity.log(for: $0)?.status == .done }) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).font(.system(size: 14))
                    }
                }
            }
        }
    }

    private func previewCard(_ preview: SchedulePreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header(preview.title, icon: "arrow.triangle.2.circlepath")
            ForEach(preview.lines, id: \.self) { line in
                Text(line).font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.8))
            }
            ForEach(preview.warnings, id: \.self) { warning in
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(AppFont.regular(12))
                    .foregroundStyle(Color(red: 0.7, green: 0.45, blue: 0.1))
            }
            if preview.applied {
                Label("Applied", systemImage: "checkmark").font(AppFont.semibold(14)).foregroundStyle(.green)
            } else if preview.discarded {
                Text("Discarded").font(AppFont.medium(14)).foregroundStyle(ink.opacity(0.45))
            } else {
                HStack(spacing: 10) {
                    Button {
                        coach.applyPreview(preview.id, planStore: planStore, taskStore: taskStore)
                    } label: {
                        Text("Apply").font(AppFont.semibold(14)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(ink, in: Capsule())
                    }
                    Button {
                        coach.discardPreview(preview.id)
                    } label: {
                        Text("Discard").font(AppFont.semibold(14)).foregroundStyle(ink)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(Color(white: 0.94), in: Capsule())
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func deleteCard(_ card: DeletePreview) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            header("Delete on \(card.day.formatted(.dateTime.weekday(.wide).day().month(.abbreviated)))?", icon: "trash")
            ForEach(card.lines, id: \.self) { line in
                Text(line).font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.8))
            }
            if card.applied {
                Label("Deleted", systemImage: "checkmark").font(AppFont.semibold(14)).foregroundStyle(.green)
            } else if card.discarded {
                Text("Kept").font(AppFont.medium(14)).foregroundStyle(ink.opacity(0.45))
            } else {
                HStack(spacing: 10) {
                    Button {
                        coach.confirmDelete(card.id, planStore: planStore, taskStore: taskStore)
                    } label: {
                        Text("Delete").font(AppFont.semibold(14)).foregroundStyle(.white)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(Color(red: 0.85, green: 0.25, blue: 0.25), in: Capsule())
                    }
                    Button {
                        coach.cancelDelete(card.id)
                    } label: {
                        Text("Keep").font(AppFont.semibold(14)).foregroundStyle(ink)
                            .frame(maxWidth: .infinity).frame(height: 38)
                            .background(Color(white: 0.94), in: Capsule())
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var statsCard: some View {
        let weekStart = ScheduleEngine.weekStart(Date())
        let weekEnd = Calendar.current.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
        let week = activity.completion(plan: planStore.plan, from: weekStart, to: weekEnd)
        let weeks = planStore.plan.map { ScheduleEngine.weeklyKm($0) } ?? []
        let maxKm = max(weeks.map(\.km).max() ?? 1, 1)
        return VStack(alignment: .leading, spacing: 10) {
            header("This week", icon: "chart.bar")
            HStack(spacing: 16) {
                stat("\(week.done)/\(week.planned)", "done")
                stat("\(week.missed)", "missed")
                stat("\(activity.streak(plan: planStore.plan))", "day streak")
            }
            if !weeks.isEmpty {
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(weeks.suffix(8), id: \.start) { week in
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(blue.opacity(week.start == weekStart ? 1 : 0.45))
                                .frame(height: max(4, 48 * week.km / maxKm))
                            Text(week.start.formatted(.dateTime.day()))
                                .font(AppFont.regular(9)).foregroundStyle(ink.opacity(0.45))
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 64)
                Text("Planned km per week").font(AppFont.regular(11)).foregroundStyle(ink.opacity(0.45))
            }
        }
    }

    private var predictionCard: some View {
        let goal = athlete.profile.goals.first(where: \.isRace)
        let prediction = goal.flatMap {
            RacePredictor.predict(goal: $0, target: athlete.profile.targets.first(where: { t in t.goal == goal }), health: health, plan: planStore.plan, activity: activity, profile: athlete.profile)
        }
        return VStack(alignment: .leading, spacing: 8) {
            header("Race prediction", icon: "flag.checkered")
            if let prediction {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(prediction.predictedText).font(AppFont.bold(28)).foregroundStyle(ink)
                    if let target = prediction.targetText {
                        Text("target \(target)").font(AppFont.medium(13)).foregroundStyle(ink.opacity(0.5))
                    }
                }
                if let gap = prediction.gapText {
                    Text(gap).font(AppFont.semibold(14)).foregroundStyle(gap == "On target" || gap.contains("ahead") ? .green : blue)
                }
                Text("Based on \(prediction.basis) · \(prediction.confidence) confidence")
                    .font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.5))
                ForEach(prediction.suggestions.prefix(3), id: \.self) { suggestion in
                    Text("• \(suggestion)").font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.75))
                }
            } else {
                Text("Add a recent PB or connect Apple Health to predict.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            }
        }
    }

    private var checkInCard: some View {
        let checkIn = activity.checkIn(on: Date())
        return VStack(alignment: .leading, spacing: 8) {
            header("Today's check-in", icon: "heart.text.square")
            if let checkIn {
                HStack(spacing: 16) {
                    stat("\(Int(checkIn.readiness * 100))%", "readiness")
                    stat("\(checkIn.energy)/5", "energy")
                    stat("\(checkIn.sleep)/5", "sleep")
                    stat("\(checkIn.soreness)/5", "soreness")
                }
                Text(checkIn.advice).font(AppFont.regular(13)).foregroundStyle(ink.opacity(0.75))
            } else {
                Text("No check-in yet today.").font(AppFont.regular(14)).foregroundStyle(ink.opacity(0.5))
            }
        }
    }

    private var healthCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            header("Apple Health", icon: "heart.fill")
            HStack(spacing: 16) {
                stat(health.restingHR.map { "\(Int($0))" } ?? "—", "resting HR")
                stat(health.hrv.map { "\(Int($0))" } ?? "—", "HRV ms")
                stat(health.vo2Max.map { String(format: "%.1f", $0) } ?? "—", "VO2 max")
                stat(health.sleepHours.map { String(format: "%.1fh", $0) } ?? "—", "sleep")
            }
            ForEach(health.workouts.prefix(3)) { workout in
                HStack {
                    Text("\(workout.name) · \(workout.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))")
                        .font(AppFont.medium(13)).foregroundStyle(ink)
                    Spacer()
                    Text("\(workout.minutes) min\(workout.paceText.map { " · \($0)" } ?? "")")
                        .font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.5))
                }
            }
        }
    }

    private func sessionRow(_ session: PlanSession) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: session.kind == .gym ? "dumbbell" : session.kind == .run ? "figure.run" : "bed.double")
                .font(.system(size: 14))
                .foregroundStyle(blue)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(session.title).font(AppFont.semibold(14)).foregroundStyle(ink)
                Text(detail(session)).font(AppFont.regular(12)).foregroundStyle(ink.opacity(0.55))
            }
            Spacer(minLength: 0)
            if let log = activity.log(for: session) {
                Text(log.status == .done ? "Done" : "Skipped")
                    .font(AppFont.medium(11))
                    .foregroundStyle(log.status == .done ? .green : ink.opacity(0.4))
            }
        }
    }

    private func detail(_ session: PlanSession) -> String {
        var parts: [String] = []
        if let time = session.timeText { parts.append(time) }
        if session.durationMinutes > 0 { parts.append("\(session.durationMinutes) min") }
        if let km = session.distanceKm { parts.append(String(format: "%.1f km", km)) }
        if let pace = session.pace, !pace.isEmpty { parts.append(pace) }
        parts.append(session.intensity)
        return parts.joined(separator: " · ")
    }

    private func header(_ title: String, icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(blue)
            Text(title).font(AppFont.semibold(15)).foregroundStyle(ink)
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(AppFont.bold(18)).foregroundStyle(ink)
            Text(label).font(AppFont.regular(11)).foregroundStyle(ink.opacity(0.5))
        }
    }
}
