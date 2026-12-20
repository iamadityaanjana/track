import SwiftUI

struct MainView: View {
    @Environment(TaskStore.self) private var store
    @Environment(AthleteStore.self) private var athlete
    @Environment(PlanStore.self) private var planStore
    @Environment(AISettingsStore.self) private var settings
    @Environment(ChatStore.self) private var chatStore
    @Environment(PlanGenerator.self) private var generator
    @Environment(ActivityStore.self) private var activity
    @Environment(HealthStore.self) private var health

    let onOpenCalendar: () -> Void

    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var showingSettings = false
    @State private var showingChat = false
    @State private var showingProgress = false
    @State private var selectedSession: PlanSession?
    @State private var updatesRange: UpdatesRange = .daily
    @State private var coach = PlanCoach()
    @State private var showingComposer = false
    @State private var homeDraft = ""
    @FocusState private var composerFocused: Bool
    @State private var arcFocus: CGFloat = 0
    @State private var arcSlideStart: CGFloat?

    private let calendar = Calendar.current
    private let ink = Color(red: 0.07, green: 0.18, blue: 0.28)

    private var today: Date { calendar.startOfDay(for: Date()) }

    private var visibleOffsets: [Int] {
        let center = Int(arcFocus.rounded())
        return Array((center - 4)...(center + 4))
    }

    private func day(at offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: today) ?? today
    }

    private var weekDays: [Date] {
        let weekday = calendar.component(.weekday, from: selectedDay)
        let mondayOffset = (weekday + 5) % 7
        let monday = calendar.date(byAdding: .day, value: -mondayOffset, to: selectedDay) ?? selectedDay
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: monday) }
    }

    private var daySessions: [PlanSession] {
        planStore.plan?.sessions(on: selectedDay) ?? []
    }

    private var weekSessions: [PlanSession] {
        guard let plan = planStore.plan else { return [] }
        return plan.sessions.filter { session in
            weekDays.contains { calendar.isDate($0, inSameDayAs: session.date) }
        }
    }

    private var plannedThisWeek: Int {
        weekSessions.filter { $0.kind != .rest }.count
    }

    private var weekDistance: Double {
        weekSessions.compactMap(\.distanceKm).reduce(0, +)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            background

            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    header
                        .padding(.horizontal, 22)
                        .padding(.top, 6)

                    titleBlock
                        .padding(.top, 18)

                    weekArc
                        .padding(.top, 8)
                        .padding(.horizontal, 10)

                    sessionCards
                        .padding(.horizontal, 18)
                        .padding(.top, 18)

                    updates
                        .padding(.horizontal, 18)
                        .padding(.top, 22)

                    progressCard
                        .padding(.horizontal, 18)
                        .padding(.top, 14)

                    if generator.isGenerating {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                                .tint(ink)
                            Text(generator.progressText.isEmpty ? "Generating your plan" : generator.progressText)
                                .font(AppFont.medium(14))
                                .foregroundStyle(ink.opacity(0.75))
                                .contentTransition(.numericText())
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .liquidGlass(in: Capsule())
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                    } else {
                        Button {
                            Task { await generatePlan() }
                        } label: {
                            Text(planStore.plan == nil ? "Generate training plan" : "Regenerate training plan")
                                .font(AppFont.semibold(15))
                                .foregroundStyle(ink)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                                .liquidGlass(in: Capsule(), interactive: true)
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                    }

                    if let error = generator.errorMessage {
                        Text(error)
                            .font(AppFont.regular(13))
                            .foregroundStyle(Color(red: 0.62, green: 0.22, blue: 0.22))
                            .padding(.horizontal, 22)
                            .padding(.top, 8)
                    }
                }
                .padding(.bottom, 108)
            }

            if showingComposer {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { closeComposer() }
            }

            VStack(spacing: 10) {
                Spacer()
                if showingComposer {
                    composerBar
                        .padding(.horizontal, 14)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                menuBar
                    .padding(.horizontal, 18)
                    .padding(.bottom, 6)
            }
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
        .sheet(isPresented: $showingProgress) { ProgressDashboard() }
        .sheet(item: $selectedSession) { session in
            SessionDetailView(session: session)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
        .fullScreenCover(isPresented: $showingChat) {
            PlanChatView(
                coach: coach,
                generator: generator,
                onClose: { showingChat = false },
                onOpenCalendar: {
                    showingChat = false
                    onOpenCalendar()
                }
            )
        }
        .onAppear {
            selectedDay = today
            arcFocus = 0
            coach.attach(chatStore)
            if let plan = planStore.plan, !store.tasks.contains(where: { $0.planSessionID != nil }) {
                store.replacePlanSessions(plan.sessions)
            }
        }
    }

    private var background: some View {
        LinearGradient(
            colors: [
                Color(red: 0.45, green: 0.78, blue: 0.95),
                Color(red: 0.62, green: 0.84, blue: 0.96),
                Color(red: 0.86, green: 0.93, blue: 0.97),
                Color(red: 0.96, green: 0.97, blue: 0.96),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 12) {
            Circle()
                .fill(.white.opacity(0.55))
                .frame(width: 44, height: 44)
                .overlay {
                    Image(systemName: "figure.run")
                        .font(AppFont.semibold(18))
                        .foregroundStyle(ink)
                }

            VStack(alignment: .leading, spacing: 1) {
                Text(greeting)
                    .font(AppFont.semibold(16))
                    .foregroundStyle(ink)
                Text(selectedDay.formatted(.dateTime.day().month(.abbreviated)))
                    .font(AppFont.regular(13))
                    .foregroundStyle(ink.opacity(0.5))
            }

            Spacer()
        }
    }

    private var menuBar: some View {
        HStack(spacing: 0) {
            menuItem("calendar", "Calendar", action: onOpenCalendar)
            menuItem("chart.bar", "Progress") { showingProgress = true }
            menuItem("sparkles", "Coach", action: openComposer)
            menuItem("gearshape", "Settings") { showingSettings = true }
        }
        .padding(.horizontal, 8)
        .frame(height: 64)
        .liquidGlass(in: Capsule(), interactive: true)
        .shadow(color: .black.opacity(0.10), radius: 18, y: 8)
    }

    private func menuItem(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(AppFont.semibold(19))
                Text(title)
                    .font(AppFont.medium(11))
            }
            .foregroundStyle(ink)
            .frame(maxWidth: .infinity)
            .frame(height: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var titleBlock: some View {
        VStack(spacing: 4) {
            Text("Training rhythm")
                .font(AppFont.medium(13))
                .foregroundStyle(ink.opacity(0.48))
            Text(planTitle)
                .font(.system(size: 36, weight: .regular, design: .serif))
                .foregroundStyle(ink)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private var weekArc: some View {
        GeometryReader { geo in
            let layout = WeekArcLayout(size: geo.size)
            let dayWidth = max(geo.size.width / 6, 1)

            ZStack {
                layout.arcPath(from: 0, to: 1)
                    .stroke(.white.opacity(0.34), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                layout.arcPath(from: 0, to: 0.5)
                    .stroke(.white, style: StrokeStyle(lineWidth: 5, lineCap: .round))

                ForEach(visibleOffsets, id: \.self) { offset in
                    let delta = CGFloat(offset) - arcFocus
                    let t = 0.5 + delta / 6
                    Capsule()
                        .fill(.white.opacity(delta <= 0 ? 0.85 : 0.34))
                        .frame(width: 1.5, height: 8)
                        .rotationEffect(layout.tangent(at: min(max(t, 0), 1)) + .degrees(90))
                        .position(layout.point(at: min(max(t, 0), 1)))
                        .opacity(t < -0.02 || t > 1.02 ? 0 : 1)
                }

                Circle()
                    .fill(.white)
                    .frame(width: 16, height: 16)
                    .shadow(color: .white.opacity(0.7), radius: 6)
                    .position(layout.point(at: 0.5))

                ForEach(visibleOffsets, id: \.self) { offset in
                    let delta = CGFloat(offset) - arcFocus
                    let t = 0.5 + delta / 6
                    let focused = abs(delta) < 0.45
                    Button {
                        focusDay(offset)
                    } label: {
                        Text(day(at: offset).formatted(.dateTime.weekday(.abbreviated)).uppercased())
                            .font(AppFont.medium(12))
                            .foregroundStyle(.white.opacity(labelOpacity(delta: delta, focused: focused)))
                            .rotationEffect(layout.tangent(at: min(max(t, 0), 1)))
                            .frame(width: 44, height: 28)
                    }
                    .buttonStyle(.plain)
                    .position(layout.inward(from: layout.point(at: min(max(t, 0), 1)), distance: 28))
                    .opacity(t < -0.02 || t > 1.02 ? 0 : 1)
                    .allowsHitTesting(t >= 0 && t <= 1)
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(
                DragGesture(minimumDistance: 2)
                    .onChanged { value in
                        if arcSlideStart == nil {
                            guard abs(value.translation.width) >= abs(value.translation.height) else { return }
                            arcSlideStart = arcFocus
                        }
                        let next = (arcSlideStart ?? arcFocus) - value.translation.width / dayWidth
                        var transaction = Transaction()
                        transaction.disablesAnimations = true
                        withTransaction(transaction) {
                            arcFocus = next
                            syncSelectedDay()
                        }
                    }
                    .onEnded { value in
                        let projected = arcFocus - value.predictedEndTranslation.width / dayWidth * 0.12
                        focusDay(Int(projected.rounded()))
                        arcSlideStart = nil
                    }
            )
        }
        .frame(height: 132)
        .padding(.horizontal, 4)
    }

    private var sessionCards: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(dayCards) { card in
                Button {
                    selectedSession = card.session
                } label: {
                    frostedCard {
                        Text(card.label)
                            .font(AppFont.medium(13))
                            .foregroundStyle(ink.opacity(0.55))
                            .lineLimit(2)
                        Text(card.value)
                            .font(AppFont.semibold(18))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                }
                .buttonStyle(.plain)
                .disabled(card.session == nil)
            }
        }
    }

    private var updates: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Plan updates")
                .font(AppFont.semibold(22))
                .foregroundStyle(ink)

            HStack(spacing: 0) {
                ForEach(UpdatesRange.allCases) { range in
                    Button {
                        updatesRange = range
                    } label: {
                        Text(range.title)
                            .font(AppFont.medium(13))
                            .foregroundStyle(updatesRange == range ? ink : ink.opacity(0.4))
                            .frame(maxWidth: .infinity)
                            .frame(height: 32)
                            .background(updatesRange == range ? .white : .clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(4)
            .liquidGlass(in: Capsule())

            VStack(alignment: .leading, spacing: 8) {
                Text(updateText)
                    .font(AppFont.regular(15))
                    .foregroundStyle(ink.opacity(0.72))
                if let session = daySessions.first(where: { $0.kind != .rest }) ?? daySessions.first, updatesRange == .daily {
                    Text(session.why)
                        .font(AppFont.regular(14))
                        .foregroundStyle(ink.opacity(0.55))
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }

    private var progressCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("This week")
                        .font(AppFont.semibold(18))
                        .foregroundStyle(ink)
                    Text("Sessions planned")
                        .font(AppFont.regular(13))
                        .foregroundStyle(ink.opacity(0.45))
                }
                Spacer()
                Text("\(plannedThisWeek)")
                    .font(AppFont.semibold(28))
                    .foregroundStyle(ink)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.7))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [
                                    Color(red: 0.99, green: 0.76, blue: 0.38),
                                    Color(red: 0.62, green: 0.50, blue: 0.92),
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(plannedThisWeek == 0 ? 0 : 18, geo.size.width * weekProgress))
                }
            }
            .frame(height: 8)

            HStack {
                Text(String(format: "%.1f km", weekDistance))
                    .font(AppFont.regular(13))
                    .foregroundStyle(ink.opacity(0.5))
                Spacer()
                Text(athlete.profile.goals.map(\.title).joined(separator: " · "))
                    .font(AppFont.regular(13))
                    .foregroundStyle(ink.opacity(0.5))
                    .lineLimit(1)
            }
        }
        .padding(16)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var composerBar: some View {
        HStack(spacing: 10) {
            TextField("Ask your coach...", text: $homeDraft, axis: .vertical)
                .font(AppFont.medium(16))
                .foregroundStyle(ink)
                .lineLimit(1...4)
                .focused($composerFocused)
                .submitLabel(.send)
                .onSubmit(submitFromKeyboard)
                .onChange(of: homeDraft) { _, value in
                    if value.contains("\n") {
                        homeDraft = value.replacingOccurrences(of: "\n", with: "")
                        submitFromKeyboard()
                    }
                }

            if !composerFocused {
                Button(action: closeComposer) {
                    Image(systemName: "xmark")
                        .font(AppFont.semibold(14))
                        .foregroundStyle(ink.opacity(0.7))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
            }

            Button(action: sendFromHome) {
                Image(systemName: "arrow.up")
                    .font(AppFont.bold(15))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .liquidGlass(in: Circle(), tint: ink, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(homeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .opacity(homeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 16, y: 6)
    }

    private func frostedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
        .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 10, y: 4)
    }

    private var greeting: String {
        let hour = calendar.component(.hour, from: Date())
        if hour < 12 { return "Morning" }
        if hour < 17 { return "Afternoon" }
        return "Evening"
    }

    private var planTitle: String {
        athlete.profile.goals.first?.title ?? "Your training week"
    }

    private var weekProgress: CGFloat {
        let total = max(plannedThisWeek, 1)
        let done = weekSessions.filter { $0.kind != .rest && $0.date < today }.count
        if done == 0 { return CGFloat(plannedThisWeek) / 7 }
        return CGFloat(done) / CGFloat(total)
    }

    private var updateText: String {
        switch updatesRange {
        case .daily:
            let purposes = daySessions.map(\.purpose).filter { !$0.isEmpty }
            return purposes.isEmpty
                ? planStore.plan?.summary ?? "Generate a plan, then ask the coach to adjust any day."
                : purposes.joined(separator: " · ")
        case .weekly:
            return "\(plannedThisWeek) sessions and \(String(format: "%.1f", weekDistance)) km are planned this week."
        case .monthly:
            let days = Set((planStore.plan?.sessions ?? []).filter { $0.kind != .rest }.map { calendar.startOfDay(for: $0.date) })
            return "\(days.count) training days are on the current plan."
        }
    }

    private func labelOpacity(delta: CGFloat, focused: Bool) -> Double {
        if focused { return 1 }
        if delta < 0 { return 0.88 }
        return 0.38
    }

    private func focusDay(_ offset: Int) {
        withAnimation(.spring(response: 0.42, dampingFraction: 0.86)) {
            arcFocus = CGFloat(offset)
            selectedDay = day(at: offset)
        }
    }

    private func syncSelectedDay() {
        let focused = day(at: Int(arcFocus.rounded()))
        if !calendar.isDate(focused, inSameDayAs: selectedDay) {
            selectedDay = focused
        }
    }

    private var dayCards: [DayCard] {
        let active = daySessions.filter { $0.kind != .rest }
        if active.count >= 2 {
            let total = active.reduce(0) { $0 + $1.durationMinutes }
            return [
                DayCard(id: "first", label: active[0].title, value: sessionMetric(active[0]), session: active[0]),
                DayCard(id: "second", label: active[1].title, value: sessionMetric(active[1]), session: active[1]),
                DayCard(id: "total", label: "Total", value: "\(total) min", session: active[0]),
            ]
        }
        if let session = active.first ?? daySessions.first {
            return [
                DayCard(id: "session", label: session.title, value: sessionMetric(session), session: session),
                DayCard(id: "time", label: "Duration", value: session.durationMinutes > 0 ? "\(session.durationMinutes) min" : "Rest", session: session),
                DayCard(id: "effort", label: "Intensity", value: session.intensity.capitalized, session: session),
            ]
        }
        return [
            DayCard(id: "plan", label: "Plan", value: planStore.plan == nil ? "None" : "Rest", session: nil),
            DayCard(id: "week", label: "This week", value: "\(plannedThisWeek)", session: nil),
            DayCard(id: "goal", label: "Goal", value: athlete.profile.goals.first?.title ?? "Set", session: nil),
        ]
    }

    private func sessionMetric(_ session: PlanSession) -> String {
        if let km = session.distanceKm, km > 0 { return String(format: "%.1f km", km) }
        if session.durationMinutes > 0 { return "\(session.durationMinutes) min" }
        return session.kind == .rest ? "Rest" : session.intensity.capitalized
    }

    private func openComposer() {
        withAnimation(.spring(response: 0.36, dampingFraction: 0.86)) {
            showingComposer = true
        }
        composerFocused = true
    }

    private func closeComposer() {
        composerFocused = false
        withAnimation(.spring(response: 0.32, dampingFraction: 0.9)) {
            showingComposer = false
        }
    }

    private func submitFromKeyboard() {
        if homeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            closeComposer()
        } else {
            sendFromHome()
        }
    }

    private func sendFromHome() {
        let text = homeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        homeDraft = ""
        closeComposer()
        coach.attach(chatStore)
        coach.startNewChat()
        showingChat = true
        Task {
            await coach.send(
                text,
                settings: settings,
                planStore: planStore,
                taskStore: store,
                athlete: athlete,
                generator: generator,
                activity: activity,
                health: health
            )
        }
    }

    private func generatePlan() async {
        guard settings.hasKey else {
            showingSettings = true
            generator.errorMessage = "Add an API key in Settings first."
            return
        }
        generator.start(profile: athlete.profile, settings: settings, planStore: planStore, taskStore: store)
    }
}

private struct DayCard: Identifiable {
    var id: String
    var label: String
    var value: String
    var session: PlanSession?
}

private enum UpdatesRange: String, CaseIterable, Identifiable {
    case daily, weekly, monthly
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

private struct WeekArcLayout {
    let size: CGSize

    private var radius: CGFloat { size.width * 0.92 }
    private var center: CGPoint { CGPoint(x: size.width / 2, y: 28 + radius) }
    private var spread: CGFloat { 0.62 }

    func point(at t: CGFloat) -> CGPoint {
        let theta = -.pi / 2 - spread + t * spread * 2
        return CGPoint(
            x: center.x + radius * cos(theta),
            y: center.y + radius * sin(theta)
        )
    }

    func inward(from point: CGPoint, distance: CGFloat) -> CGPoint {
        let dx = center.x - point.x
        let dy = center.y - point.y
        let length = max(hypot(dx, dy), 1)
        return CGPoint(x: point.x + dx / length * distance, y: point.y + dy / length * distance)
    }

    func tangent(at t: CGFloat) -> Angle {
        let theta = -.pi / 2 - spread + t * spread * 2
        return .radians(theta + .pi / 2)
    }

    func arcPath(from start: CGFloat, to end: CGFloat) -> Path {
        var path = Path()
        let span = max(end - start, 0.001)
        let steps = max(Int(span * 40), 1)
        path.move(to: point(at: start))
        for step in 1...steps {
            path.addLine(to: point(at: start + span * CGFloat(step) / CGFloat(steps)))
        }
        return path
    }
}

private struct SessionDetailView: View {
    let session: PlanSession
    @Environment(ActivityStore.self) private var activity
    @Environment(PlanStore.self) private var planStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(\.dismiss) private var dismiss
    @State private var moveDate = Date()
    @State private var showingMove = false
    private let ink = Color(red: 0.07, green: 0.18, blue: 0.28)

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text(session.title)
                    .font(AppFont.semibold(26))
                    .foregroundStyle(ink)
                Text(session.purpose)
                    .font(AppFont.medium(15))
                    .foregroundStyle(ink.opacity(0.6))
                detail("Why this workout", session.why)
                detail("Intensity", session.intensity.capitalized)
                if let time = session.timeText { detail("Start", time) }
                detail("Duration", session.durationMinutes > 0 ? "\(session.durationMinutes) min" : "—")
                if let km = session.distanceKm { detail("Distance", String(format: "%.1f km", km)) }
                if let pace = session.pace, !pace.isEmpty { detail("Pace", pace) }
                if !session.warmup.isEmpty { detail("Warm-up", session.warmup) }
                if !session.cooldown.isEmpty { detail("Cooldown", session.cooldown) }
                if !session.exercises.isEmpty {
                    Text("Exercises")
                        .font(AppFont.semibold(18))
                        .foregroundStyle(ink)
                    ForEach(session.exercises) { exercise in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(exercise.name).font(AppFont.medium(16)).foregroundStyle(ink)
                            Text("\(exercise.sets) sets · \(exercise.reps) · \(exercise.restSeconds)s rest")
                                .font(AppFont.regular(13))
                                .foregroundStyle(ink.opacity(0.55))
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(white: 0.96), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                if session.kind != .rest {
                    sessionActions
                }
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.white)
        .presentationBackground(.white)
    }

    private var sessionActions: some View {
        let status = activity.log(for: session)?.status
        return VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    if status == .done { activity.clear(session) } else { activity.mark(session, status: .done) }
                } label: {
                    Label(status == .done ? "Done" : "Mark done", systemImage: status == .done ? "checkmark.circle.fill" : "checkmark.circle")
                        .font(AppFont.semibold(14))
                        .foregroundStyle(status == .done ? .white : ink)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(status == .done ? Color.green : Color(white: 0.94), in: Capsule())
                }
                Button {
                    activity.mark(session, status: .skipped)
                } label: {
                    Label(status == .skipped ? "Skipped" : "Skip", systemImage: "forward.end")
                        .font(AppFont.semibold(14))
                        .foregroundStyle(ink)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(Color(white: 0.94), in: Capsule())
                }
            }
            .buttonStyle(.plain)

            Button {
                moveDate = session.date
                withAnimation { showingMove.toggle() }
            } label: {
                Label("Move to another day", systemImage: "calendar.badge.clock")
                    .font(AppFont.semibold(14))
                    .foregroundStyle(ink)
                    .frame(maxWidth: .infinity).frame(height: 42)
                    .background(Color(white: 0.94), in: Capsule())
            }
            .buttonStyle(.plain)

            if showingMove {
                DatePicker("New day", selection: $moveDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                Button {
                    planStore.checkpoint("Moved \(session.title)")
                    if planStore.moveSession(from: session.date, to: moveDate, kind: session.kind) {
                        taskStore.replacePlanSessions(planStore.plan?.sessions ?? [])
                    }
                    dismiss()
                } label: {
                    Text("Move \(session.title)").font(AppFont.semibold(14)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).frame(height: 42)
                        .background(ink, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(Calendar.current.isDate(moveDate, inSameDayAs: session.date))
            }
        }
        .padding(.top, 6)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(AppFont.medium(13)).foregroundStyle(ink.opacity(0.5))
            Text(value).font(AppFont.regular(16)).foregroundStyle(ink)
        }
    }
}
