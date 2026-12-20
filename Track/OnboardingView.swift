import SwiftUI
import UIKit

struct OnboardingView: View {
    @Environment(AthleteStore.self) private var athlete

    @State private var draft = AthleteProfile()
    @State private var sheet: Sheet?
    @State private var picker: FieldPicker?
    @State private var paceMinutes = 5
    @State private var paceSeconds = 30
    @State private var limitsVisited = false
    @State private var showDone = false
    @State private var sparkle = false

    private let sky = Color(red: 0.45, green: 0.78, blue: 0.98)
    private let blue = Color(red: 0.18, green: 0.52, blue: 0.96)
    private let ink = Color(red: 0.10, green: 0.12, blue: 0.16)

    var body: some View {
        ZStack {
            welcome
                .scaleEffect(sheet == nil && !showDone ? 1 : 0.94)
                .blur(radius: sheet == nil && !showDone ? 0 : 8)
                .allowsHitTesting(sheet == nil && !showDone)

            if sheet != nil || showDone {
                Color.black.opacity(0.28).ignoresSafeArea()
            }

            if let sheet {
                sheetCard(sheet)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if showDone {
                doneCard
                    .transition(.opacity)
            }
        }
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: sheet)
        .animation(.easeInOut(duration: 0.35), value: showDone)
        .preferredColorScheme(.light)
        .onAppear(perform: seedDraft)
        .sheet(item: $picker) { item in
            pickerSheet(item)
                .presentationDetents([.height(item.height)])
                .presentationDragIndicator(.visible)
        }
    }

    private var welcome: some View {
        ZStack {
            LinearGradient(
                colors: [sky, Color(red: 0.78, green: 0.90, blue: 0.99), Color(red: 0.90, green: 0.95, blue: 0.99)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            Circle()
                .fill(Color.white.opacity(0.28))
                .frame(width: 260, height: 260)
                .blur(radius: 8)
                .offset(x: 120, y: -280)

            VStack(spacing: 0) {
                Spacer(minLength: 36)

                ZStack {
                    Circle()
                        .fill(blue)
                        .frame(width: 44, height: 44)
                    Image("ph-person-simple-run")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 22, height: 22)
                        .foregroundStyle(.white)
                }
                .padding(.bottom, 22)

                Text("Welcome.\nLet’s get you\nstraight into it!")
                    .font(AppFont.bold(34))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(ink)
                    .padding(.bottom, 22)

                Button {
                    openNextSheet()
                } label: {
                    HStack(spacing: 8) {
                        Text("Start setup")
                            .font(AppFont.semibold(15))
                        Image(systemName: "arrow.right")
                            .font(AppFont.semibold(12))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .liquidGlass(in: Capsule(), tint: blue, interactive: true)
                }
                .buttonStyle(.plain)

                Spacer()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Complete your profile")
                        .font(AppFont.medium(15))
                        .foregroundStyle(ink.opacity(0.62))
                        .padding(.horizontal, 6)

                    VStack(spacing: 0) {
                        ForEach(Array(checklist.enumerated()), id: \.element.id) { index, item in
                            Button {
                                if item.unlocked || item.done { sheet = item.sheet }
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(AppFont.semibold(16))
                                            .foregroundStyle(ink)
                                            .lineLimit(1)
                                        Text(item.subtitle)
                                            .font(AppFont.regular(13))
                                            .foregroundStyle(Color(white: 0.50))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    ZStack {
                                        Circle()
                                            .fill(Color(red: 0.90, green: 0.94, blue: 0.98))
                                            .frame(width: 42, height: 42)
                                        Image(systemName: item.done ? "checkmark" : item.symbol)
                                            .font(AppFont.semibold(15))
                                            .foregroundStyle(blue)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                            }
                            .buttonStyle(.plain)
                            .disabled(!item.unlocked && !item.done)

                            if index < checklist.count - 1 {
                                Divider().padding(.leading, 16)
                            }
                        }
                    }
                    .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: blue.opacity(0.10), radius: 18, y: 8)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 18)
            }
        }
    }

    private func sheetCard(_ sheet: Sheet) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 54)
            VStack(spacing: 0) {
                Capsule()
                    .fill(ink.opacity(0.18))
                    .frame(width: 42, height: 5)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                HStack {
                    Button(action: goBack) {
                        Image(systemName: "chevron.left")
                            .font(AppFont.semibold(16))
                            .foregroundStyle(ink)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        self.sheet = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(AppFont.semibold(15))
                            .foregroundStyle(ink)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 4)

                sheetBody(sheet)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(BlueWash())
            .clipShape(RoundedRectangle(cornerRadius: 40, style: .continuous))
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
        }
        .ignoresSafeArea(edges: .bottom)
    }

    @ViewBuilder
    private func sheetBody(_ sheet: Sheet) -> some View {
        switch sheet {
        case .goals: goalsSheet
        case .week: weekSheet
        case .running: runningSheet
        case .gym: limitsSheet
        case .limits: limitsSheet
        case .commit: commitSheet
        }
    }

    private var goalsSheet: some View {
        sentenceSheet(continueEnabled: goalsReady) {
            GlowOrb()
                .padding(.bottom, 18)

            sentenceLine {
                Text("My goal is to")
                if draft.goals.isEmpty {
                    chip(nil, width: 78) { picker = .goals }
                } else {
                    ForEach(draft.goals) { goal in
                        chip(goal.title) { picker = .goals }
                    }
                }
            }

            ForEach(draft.goals.filter(\.isRace)) { goal in
                sentenceLine {
                    Text(goal.title)
                    Text("by")
                    chip(targetDate(goal).formatted(.dateTime.day().month(.abbreviated))) {
                        picker = .date(goal)
                    }
                }
                sentenceLine {
                    Text("in")
                    chip(emptyToNil(performance(goal)), width: 84) {
                        picker = .performance(goal)
                    }
                }
            }
        } continueAction: {
            sheet = .week
        }
    }

    private var weekSheet: some View {
        sentenceSheet(continueEnabled: draft.preferredWeekdays.count == draft.weeklyAvailability) {
            if draft.needsRunning {
                sentenceLine {
                    Text("I'll run")
                    chip(dayCount(runDays)) { picker = .runDays }
                    Text("a week")
                }
            }
            sentenceLine {
                Text(draft.needsRunning ? "and lift" : "I'll lift")
                chip(dayCount(gymDays)) { picker = .gymDays }
                Text("a week")
            }
            sentenceLine {
                Text("training on")
                chip(emptyToNil(preferredDayText), width: 92) { picker = .preferredDays }
            }
        } continueAction: {
            sheet = draft.needsRunning ? .running : .limits
        }
    }

    private var runningSheet: some View {
        sentenceSheet(continueEnabled: draft.runningExperience != nil) {
            sentenceLine {
                Text("I run at a")
                chip(draft.runningExperience?.title, width: 78) { picker = .runningLevel }
                Text("level")
            }
            sentenceLine {
                Text("current pace")
                chip(paceText) { picker = .pace }
                Text("/ km")
            }
            ForEach([FitnessGoal.fiveK, .tenK, .halfMarathon]) { goal in
                sentenceLine {
                    Text("\(goal.title) PB")
                    chip(emptyToNil(pb(goal)), width: 72) { picker = .pb(goal) }
                }
            }
        } continueAction: {
            draft.currentPaceSecondsPerKm = paceMinutes * 60 + paceSeconds
            sheet = .limits
        }
    }

    private var limitsSheet: some View {
        sentenceSheet(continueEnabled: true) {
            sentenceLine {
                Text("I rest on")
                chip(emptyToNil(restDayText), width: 84) { picker = .restDays }
            }
            sentenceLine {
                Text("injuries")
                chip(emptyToNil(draft.injuries), width: 88) { picker = .injuries }
            }
            sentenceLine {
                Text("avoid")
                chip(emptyToNil(draft.avoidExercises), width: 88) { picker = .avoid }
            }
        } continueAction: {
            limitsVisited = true
            sheet = .commit
        }
    }

    private var commitSheet: some View {
        VStack(spacing: 0) {
            Spacer()
            GlowOrb()
                .padding(.bottom, 22)

            VStack(spacing: 10) {
                sentenceLine {
                    Text("My goal is to")
                    ForEach(draft.goals) { goal in
                        chip(goal.title) {}
                    }
                }
                sentenceLine {
                    if draft.needsRunning {
                        chip("Run \(runDays)") {}
                    }
                    chip("Lift \(gymDays)") {}
                    Text("days a week")
                }
            }

            Spacer()

            Button(action: finishCommit) {
                Text("Set goal")
                    .font(AppFont.semibold(16))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .liquidGlass(in: Capsule(), tint: blue, interactive: true)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .padding(.horizontal, 18)
    }

    private var doneCard: some View {
        ZStack {
            BlueWash().ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Button {
                        showDone = false
                        sheet = .commit
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(AppFont.semibold(16))
                            .foregroundStyle(ink)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Button {
                        var saved = draft
                        saved.targets = saved.targets.filter { saved.goals.contains($0.goal) }
                        saved.currentPaceSecondsPerKm = paceMinutes * 60 + paceSeconds
                        athlete.complete(saved)
                    } label: {
                        Image(systemName: "xmark")
                            .font(AppFont.semibold(15))
                            .foregroundStyle(ink)
                            .frame(width: 36, height: 36)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                Text("Goal set!")
                    .font(AppFont.bold(34))
                    .foregroundStyle(ink)
                    .padding(.top, 24)

                FlowLayout(spacing: 8) {
                    ForEach(draft.goals) { goal in
                        Text(goal.title)
                            .font(AppFont.medium(13))
                            .foregroundStyle(blue)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.white, in: Capsule())
                    }
                    Text(weekSummary)
                        .font(AppFont.medium(13))
                        .foregroundStyle(blue)
                        .lineLimit(1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.white, in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.top, 14)

                Spacer()

                ZStack {
                    GlowOrb(size: 72)
                    Image(systemName: "sparkle")
                        .font(AppFont.bold(16))
                        .foregroundStyle(.white)
                        .offset(x: -58, y: -28)
                        .opacity(sparkle ? 1 : 0.2)
                    Image(systemName: "sparkle")
                        .font(AppFont.bold(11))
                        .foregroundStyle(sky)
                        .offset(x: 54, y: 36)
                        .opacity(sparkle ? 1 : 0.2)
                }

                Spacer()

                VStack(spacing: 12) {
                    Text("Hot tip")
                        .font(AppFont.semibold(15))
                        .foregroundStyle(blue)
                    Text("You’re more likely to hit race day if the week is built around the days you can actually train.")
                        .font(AppFont.regular(15))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(ink.opacity(0.72))
                    ShareLink(item: shareText) {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("Share goal")
                            Spacer()
                            Image(systemName: "arrow.right")
                        }
                        .font(AppFont.medium(16))
                        .foregroundStyle(ink)
                        .padding(.horizontal, 16)
                        .frame(height: 48)
                        .background(Color(red: 0.93, green: 0.95, blue: 0.98), in: Capsule())
                    }
                }
                .padding(18)
                .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .padding(.horizontal, 18)

                Button("Close") {
                    var saved = draft
                    saved.targets = saved.targets.filter { saved.goals.contains($0.goal) }
                    saved.currentPaceSecondsPerKm = paceMinutes * 60 + paceSeconds
                    athlete.complete(saved)
                }
                .font(AppFont.medium(17))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .liquidGlass(in: Capsule(), tint: blue, interactive: true)
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 22)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                sparkle = true
            }
        }
    }

    private func sentenceSheet<Content: View>(
        continueEnabled: Bool,
        @ViewBuilder content: () -> Content,
        continueAction: @escaping () -> Void
    ) -> some View {
        VStack(spacing: 0) {
            Spacer()
            content()
            Spacer()
            Button(action: continueAction) {
                Text("Continue")
                    .font(AppFont.semibold(16))
                    .foregroundStyle(continueEnabled ? Color.white : ink.opacity(0.35))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .liquidGlass(in: Capsule(), tint: continueEnabled ? blue : nil, interactive: true)
            }
            .disabled(!continueEnabled)
            .padding(.horizontal, 22)
            .padding(.bottom, 22)
        }
        .padding(.horizontal, 16)
    }

    private func sentenceLine<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        FlowLayout(spacing: 8) {
            content()
        }
        .font(AppFont.regular(22))
        .foregroundStyle(ink)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 3)
    }

    private func chip(_ title: String?, width: CGFloat = 72, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text(title)
                    .font(AppFont.medium(16))
                    .foregroundStyle(blue)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white, in: Capsule())
            } else {
                DottedBlank(width: width)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func pickerSheet(_ item: FieldPicker) -> some View {
        NavigationStack {
            Group {
                switch item {
                case .goals:
                    List(FitnessGoal.allCases) { goal in
                        Button {
                            toggle(goal)
                        } label: {
                            HStack {
                                Text(goal.title)
                                Spacer()
                                if draft.goals.contains(goal) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                case .date(let goal):
                    DatePicker("Target date", selection: targetDateBinding(goal), in: Date()..., displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .padding()
                case .performance(let goal):
                    if goal.isRace {
                        raceTimeWheel(goal: goal, text: performanceBinding(goal), seedIfEmpty: true)
                    } else {
                        TextField(goal.performancePrompt, text: performanceBinding(goal))
                            .textFieldStyle(.roundedBorder)
                            .padding()
                    }
                case .daysPerWeek:
                    Picker("Days", selection: $draft.weeklyAvailability) {
                        ForEach(1...7, id: \.self) { Text("\($0) days").tag($0) }
                    }
                    .pickerStyle(.wheel)
                    .onChange(of: draft.weeklyAvailability) { _, _ in trimPreferredDays() }
                case .runDays:
                    Picker("Run days", selection: runDaysBinding) {
                        ForEach(1...7, id: \.self) { Text($0 == 7 ? "Every day" : "\($0) days").tag($0) }
                    }
                    .pickerStyle(.wheel)
                case .gymDays:
                    Picker("Gym days", selection: gymDaysBinding) {
                        ForEach(0...7, id: \.self) { Text($0 == 0 ? "No gym" : "\($0) days").tag($0) }
                    }
                    .pickerStyle(.wheel)
                case .preferredDays:
                    weekdayPicker(selected: draft.preferredWeekdays, disabled: draft.restWeekdays, limit: draft.weeklyAvailability, toggle: togglePreferred)
                case .runningLevel:
                    levelPicker(selection: $draft.runningExperience)
                case .gymLevel:
                    levelPicker(selection: $draft.gymExperience)
                case .pace:
                    paceWheels
                case .pb(let goal):
                    raceTimeWheel(goal: goal, text: pbBinding(goal), seedIfEmpty: false)
                case .equipment:
                    List(GymEquipment.allCases) { item in
                        Button {
                            toggleEquipment(item)
                        } label: {
                            HStack {
                                Text(item.title)
                                Spacer()
                                if draft.equipment.contains(item) {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                case .duration:
                    Picker("Duration", selection: $draft.sessionDurationMinutes) {
                        ForEach([30, 45, 60, 75, 90], id: \.self) { Text("\($0) min").tag($0) }
                    }
                    .pickerStyle(.wheel)
                case .restDays:
                    weekdayPicker(selected: draft.restWeekdays, disabled: draft.preferredWeekdays, limit: 7, toggle: toggleRest)
                case .injuries:
                    TextField("Optional", text: $draft.injuries)
                        .textFieldStyle(.roundedBorder)
                        .padding()
                case .avoid:
                    TextField("Optional", text: $draft.avoidExercises)
                        .textFieldStyle(.roundedBorder)
                        .padding()
                }
            }
            .navigationTitle(item.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if item.canClear {
                        Button("Clear") {
                            clearPicker(item)
                            picker = nil
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        commitPicker(item)
                        picker = nil
                    }
                }
            }
        }
        .preferredColorScheme(.light)
    }

    private var paceWheels: some View {
        LoopingWheel(columns: [
            LoopingWheelColumn(values: Array(0...59), selection: $paceMinutes, padded: false),
            LoopingWheelColumn(values: Array(0...59), selection: $paceSeconds, padded: true),
        ])
        .frame(height: 216)
    }

    private func raceTimeWheel(goal: FitnessGoal, text: Binding<String>, seedIfEmpty: Bool) -> some View {
        let total = parseRaceTime(text.wrappedValue) ?? defaultRaceTime(goal)
        return LoopingWheel(columns: [
            LoopingWheelColumn(values: Array(0...23), selection: raceComponentBinding(goal: goal, text: text, component: .hour), padded: false),
            LoopingWheelColumn(values: Array(0...59), selection: raceComponentBinding(goal: goal, text: text, component: .minute), padded: true),
            LoopingWheelColumn(values: Array(0...59), selection: raceComponentBinding(goal: goal, text: text, component: .second), padded: true),
        ])
        .frame(height: 216)
        .onAppear {
            if seedIfEmpty, text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                text.wrappedValue = formatRaceTime(total, goal: goal)
            }
        }
    }

    private enum TimeComponent { case hour, minute, second }

    private func raceComponentBinding(goal: FitnessGoal, text: Binding<String>, component: TimeComponent) -> Binding<Int> {
        Binding(
            get: {
                let total = parseRaceTime(text.wrappedValue) ?? defaultRaceTime(goal)
                switch component {
                case .hour: return total / 3600
                case .minute: return (total % 3600) / 60
                case .second: return total % 60
                }
            },
            set: { value in
                var total = parseRaceTime(text.wrappedValue) ?? defaultRaceTime(goal)
                let hours = total / 3600
                let minutes = (total % 3600) / 60
                let seconds = total % 60
                switch component {
                case .hour: total = value * 3600 + minutes * 60 + seconds
                case .minute: total = hours * 3600 + value * 60 + seconds
                case .second: total = hours * 3600 + minutes * 60 + value
                }
                text.wrappedValue = formatRaceTime(total, goal: goal)
            }
        )
    }

    private func defaultRaceTime(_ goal: FitnessGoal) -> Int {
        switch goal {
        case .fiveK: 25 * 60
        case .tenK: 50 * 60
        case .halfMarathon: 110 * 60
        default: 0
        }
    }

    private func parseRaceTime(_ value: String) -> Int? {
        let parts = value.split(separator: ":").compactMap { Int($0) }
        if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
        if parts.count == 2 { return parts[0] * 60 + parts[1] }
        return nil
    }

    private func formatRaceTime(_ seconds: Int, goal: FitnessGoal) -> String {
        String(format: "%d:%02d:%02d", seconds / 3600, (seconds % 3600) / 60, seconds % 60)
    }

    private func levelPicker(selection: Binding<TrainingExperience?>) -> some View {
        List(TrainingExperience.allCases) { level in
            Button {
                selection.wrappedValue = level
            } label: {
                HStack {
                    Text(level.title)
                    Spacer()
                    if selection.wrappedValue == level {
                        Image(systemName: "checkmark")
                    }
                }
            }
        }
    }

    private func weekdayPicker(selected: [Int], disabled: [Int], limit: Int, toggle: @escaping (Int) -> Void) -> some View {
        List(Weekday.ordered, id: \.id) { day in
            Button {
                toggle(day.id)
            } label: {
                HStack {
                    Text(day.label)
                    Spacer()
                    if selected.contains(day.id) {
                        Image(systemName: "checkmark")
                    }
                }
            }
            .disabled(disabled.contains(day.id) || (!selected.contains(day.id) && selected.count >= limit))
        }
    }

    private var checklist: [CheckItem] {
        var items = [
            CheckItem(id: "goals", title: "Set goals", subtitle: goalsReady ? draft.goals.map(\.title).joined(separator: ", ") : "Race, strength, or both", symbol: "flag", sheet: .goals, done: goalsReady, unlocked: true),
            CheckItem(id: "week", title: "Training week", subtitle: weekReady ? "\(weekSummary) · \(preferredDayText)" : "Run days, gym days, preferred days", symbol: "calendar", sheet: .week, done: weekReady, unlocked: goalsReady),
        ]
        if draft.needsRunning {
            items.append(CheckItem(id: "running", title: "Running", subtitle: draft.runningExperience?.title ?? "Pace, experience, PBs", symbol: "figure.run", sheet: .running, done: draft.runningExperience != nil, unlocked: weekReady))
        }
        items.append(CheckItem(id: "limits", title: "Constraints", subtitle: limitsVisited ? "Saved" : "Rest days, injuries, avoid list", symbol: "hand.raised", sheet: .limits, done: limitsVisited, unlocked: limitsUnlocked))
        items.append(CheckItem(id: "commit", title: "Commit", subtitle: "Set your goal", symbol: "checkmark.circle", sheet: .commit, done: false, unlocked: limitsVisited))
        return items
    }

    private var goalsReady: Bool {
        !draft.goals.isEmpty && draft.goals.filter(\.isRace).allSatisfy { !performance($0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private var weekReady: Bool {
        draft.preferredWeekdays.count == draft.weeklyAvailability
    }

    private var limitsUnlocked: Bool {
        weekReady
            && (!draft.needsRunning || draft.runningExperience != nil)
    }

    private var preferredDayText: String {
        Weekday.ordered.map(\.id).filter { draft.preferredWeekdays.contains($0) }.map { Weekday.short($0) }.joined(separator: " ")
    }

    private var restDayText: String {
        Weekday.ordered.map(\.id).filter { draft.restWeekdays.contains($0) }.map { Weekday.short($0) }.joined(separator: " ")
    }

    private var paceText: String {
        String(format: "%d:%02d", paceMinutes, paceSeconds)
    }

    private var shareText: String {
        "My Track goals: \(draft.goals.map(\.title).joined(separator: ", ")), \(weekSummary)."
    }

    private var runDays: Int {
        draft.runDaysPerWeek ?? (draft.needsRunning ? draft.weeklyAvailability : 0)
    }

    private var gymDays: Int {
        draft.gymDaysPerWeek ?? 2
    }

    private var weekSummary: String {
        draft.needsRunning ? "Run \(runDays) · Lift \(gymDays) days a week" : "Lift \(gymDays) days a week"
    }

    private func dayCount(_ count: Int) -> String {
        if count == 7 { return "every day" }
        if count == 0 { return "0 days" }
        return count == 1 ? "1 day" : "\(count) days"
    }

    private var runDaysBinding: Binding<Int> {
        Binding(
            get: { runDays },
            set: { value in
                draft.runDaysPerWeek = value
                syncAvailability()
            }
        )
    }

    private var gymDaysBinding: Binding<Int> {
        Binding(
            get: { gymDays },
            set: { value in
                draft.gymDaysPerWeek = value
                syncAvailability()
            }
        )
    }

    private func syncAvailability() {
        let needed = max(draft.needsRunning ? runDays : 0, gymDays, 1)
        draft.weeklyAvailability = min(needed, 7)
        while draft.weeklyAvailability + draft.restWeekdays.count > 7 {
            draft.restWeekdays.removeLast()
        }
        trimPreferredDays()
    }

    private func emptyToNil(_ value: String) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func openNextSheet() {
        sheet = checklist.first(where: { $0.unlocked && !$0.done })?.sheet ?? .goals
    }

    private func seedDraft() {
        let calendar = Calendar.current
        if draft.targets.isEmpty {
            draft.targets = FitnessGoal.allCases.map { goal in
                GoalTarget(
                    goal: goal,
                    targetDate: calendar.date(byAdding: .weekOfYear, value: goal.isRace ? 12 : 16, to: Date()) ?? Date(),
                    performance: ""
                )
            }
        }
    }

    private func toggle(_ goal: FitnessGoal) {
        if let index = draft.goals.firstIndex(of: goal) {
            draft.goals.remove(at: index)
        } else {
            draft.goals.append(goal)
        }
    }

    private func togglePreferred(_ day: Int) {
        if let index = draft.preferredWeekdays.firstIndex(of: day) {
            draft.preferredWeekdays.remove(at: index)
        } else if draft.preferredWeekdays.count < draft.weeklyAvailability {
            draft.preferredWeekdays.append(day)
        }
    }

    private func toggleRest(_ day: Int) {
        if let index = draft.restWeekdays.firstIndex(of: day) {
            draft.restWeekdays.remove(at: index)
        } else {
            draft.restWeekdays.append(day)
        }
    }

    private func toggleEquipment(_ item: GymEquipment) {
        if item == .fullGym {
            draft.equipment = draft.equipment.contains(.fullGym) ? [] : [.fullGym]
            return
        }
        draft.equipment.removeAll { $0 == .fullGym }
        if let index = draft.equipment.firstIndex(of: item) {
            draft.equipment.remove(at: index)
        } else {
            draft.equipment.append(item)
        }
    }

    private func trimPreferredDays() {
        if draft.preferredWeekdays.count > draft.weeklyAvailability {
            draft.preferredWeekdays = Array(draft.preferredWeekdays.prefix(draft.weeklyAvailability))
        }
    }

    private func targetDate(_ goal: FitnessGoal) -> Date {
        draft.targets.first { $0.goal == goal }?.targetDate ?? Date()
    }

    private func performance(_ goal: FitnessGoal) -> String {
        draft.targets.first { $0.goal == goal }?.performance ?? ""
    }

    private func pb(_ goal: FitnessGoal) -> String {
        draft.recentPBs.first { $0.goal == goal }?.time ?? ""
    }

    private func targetDateBinding(_ goal: FitnessGoal) -> Binding<Date> {
        Binding(
            get: { targetDate(goal) },
            set: { date in
                if let index = draft.targets.firstIndex(where: { $0.goal == goal }) {
                    draft.targets[index].targetDate = date
                }
            }
        )
    }

    private func performanceBinding(_ goal: FitnessGoal) -> Binding<String> {
        Binding(
            get: { performance(goal) },
            set: { value in
                if let index = draft.targets.firstIndex(where: { $0.goal == goal }) {
                    draft.targets[index].performance = value
                }
            }
        )
    }

    private func pbBinding(_ goal: FitnessGoal) -> Binding<String> {
        Binding(
            get: { pb(goal) },
            set: { value in
                if let index = draft.recentPBs.firstIndex(where: { $0.goal == goal }) {
                    if value.isEmpty { draft.recentPBs.remove(at: index) }
                    else { draft.recentPBs[index].time = value }
                } else if !value.isEmpty {
                    draft.recentPBs.append(RacePB(goal: goal, time: value))
                }
            }
        )
    }

    private func goBack() {
        switch sheet {
        case .goals, .none:
            sheet = nil
        case .week:
            sheet = .goals
        case .running:
            sheet = .week
        case .gym, .limits:
            sheet = draft.needsRunning ? .running : .week
        case .commit:
            sheet = .limits
        }
    }

    private func finishCommit() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        sheet = nil
        showDone = true
    }

    private func clearPicker(_ item: FieldPicker) {
        switch item {
        case .goals:
            draft.goals = []
        case .date(let goal):
            targetDateBinding(goal).wrappedValue = Calendar.current.date(byAdding: .weekOfYear, value: 12, to: Date()) ?? Date()
        case .performance(let goal):
            performanceBinding(goal).wrappedValue = ""
        case .preferredDays:
            draft.preferredWeekdays = []
        case .runningLevel:
            draft.runningExperience = nil
        case .pb(let goal):
            pbBinding(goal).wrappedValue = ""
        case .restDays:
            draft.restWeekdays = []
        case .injuries:
            draft.injuries = ""
        case .avoid:
            draft.avoidExercises = ""
        default:
            break
        }
    }

    private func commitPicker(_ item: FieldPicker) {
        switch item {
        case .performance(let goal) where goal.isRace:
            if performance(goal).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                performanceBinding(goal).wrappedValue = formatRaceTime(defaultRaceTime(goal), goal: goal)
            }
        default:
            break
        }
    }
}

private struct CheckItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let symbol: String
    let sheet: Sheet
    let done: Bool
    let unlocked: Bool
}

private enum Sheet: String, Identifiable {
    case goals, week, running, gym, limits, commit
    var id: String { rawValue }
}

private enum FieldPicker: Identifiable {
    case goals, date(FitnessGoal), performance(FitnessGoal), daysPerWeek, runDays, gymDays, preferredDays
    case runningLevel, gymLevel, pace, pb(FitnessGoal), equipment, duration
    case restDays, injuries, avoid

    var id: String {
        switch self {
        case .goals: "goals"
        case .date(let goal): "date-\(goal.rawValue)"
        case .performance(let goal): "perf-\(goal.rawValue)"
        case .daysPerWeek: "days"
        case .runDays: "run-days"
        case .gymDays: "gym-days"
        case .preferredDays: "preferred"
        case .runningLevel: "run-level"
        case .gymLevel: "gym-level"
        case .pace: "pace"
        case .pb(let goal): "pb-\(goal.rawValue)"
        case .equipment: "equipment"
        case .duration: "duration"
        case .restDays: "rest"
        case .injuries: "injuries"
        case .avoid: "avoid"
        }
    }

    var title: String {
        switch self {
        case .goals: "Goals"
        case .date: "Target date"
        case .performance: "Target"
        case .daysPerWeek: "Days per week"
        case .runDays: "Run days"
        case .gymDays: "Gym days"
        case .preferredDays: "Preferred days"
        case .runningLevel, .gymLevel: "Experience"
        case .pace: "Pace"
        case .pb: "Recent PB"
        case .equipment: "Equipment"
        case .duration: "Session length"
        case .restDays: "Rest days"
        case .injuries: "Injuries"
        case .avoid: "Avoid"
        }
    }

    var canClear: Bool {
        switch self {
        case .goals, .date, .performance, .preferredDays, .runningLevel, .pb, .restDays, .injuries, .avoid:
            true
        default:
            false
        }
    }

    var height: CGFloat {
        switch self {
        case .date: 460
        case .goals, .equipment, .preferredDays, .restDays: 420
        case .pace, .pb, .performance: 340
        default: 280
        }
    }
}

private struct DottedBlank: View {
    var width: CGFloat

    var body: some View {
        Canvas { context, size in
            var path = Path()
            path.move(to: CGPoint(x: 0, y: size.height - 2))
            path.addLine(to: CGPoint(x: size.width, y: size.height - 2))
            context.stroke(
                path,
                with: .color(Color(red: 0.18, green: 0.52, blue: 0.96).opacity(0.85)),
                style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [1.2, 4.2])
            )
        }
        .frame(width: width, height: 28)
        .contentShape(Rectangle())
    }
}

private struct BlueWash: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.45, green: 0.78, blue: 0.98),
                Color(red: 0.78, green: 0.90, blue: 0.99),
                Color.white
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

private struct LoopingWheelColumn {
    var values: [Int]
    var selection: Binding<Int>
    var padded: Bool
}

private struct LoopingWheel: UIViewRepresentable {
    var columns: [LoopingWheelColumn]

    func makeCoordinator() -> Coordinator {
        Coordinator(columns: columns)
    }

    func makeUIView(context: Context) -> UIPickerView {
        let picker = UIPickerView()
        picker.dataSource = context.coordinator
        picker.delegate = context.coordinator
        picker.backgroundColor = .clear
        context.coordinator.sync(picker, animated: false)
        return picker
    }

    func updateUIView(_ picker: UIPickerView, context: Context) {
        context.coordinator.columns = columns
        context.coordinator.sync(picker, animated: false)
    }

    final class Coordinator: NSObject, UIPickerViewDataSource, UIPickerViewDelegate {
        var columns: [LoopingWheelColumn]
        private let loops = 400

        init(columns: [LoopingWheelColumn]) {
            self.columns = columns
        }

        func numberOfComponents(in pickerView: UIPickerView) -> Int {
            columns.count
        }

        func pickerView(_ pickerView: UIPickerView, numberOfRowsInComponent component: Int) -> Int {
            columns[component].values.count * loops
        }

        func pickerView(_ pickerView: UIPickerView, titleForRow row: Int, forComponent component: Int) -> String? {
            let column = columns[component]
            let value = column.values[row % column.values.count]
            return column.padded ? String(format: "%02d", value) : "\(value)"
        }

        func pickerView(_ pickerView: UIPickerView, didSelectRow row: Int, inComponent component: Int) {
            let column = columns[component]
            let value = column.values[row % column.values.count]
            column.selection.wrappedValue = value
            recenter(pickerView, component: component, row: row)
        }

        func sync(_ picker: UIPickerView, animated: Bool) {
            for component in columns.indices {
                let column = columns[component]
                let currentRow = picker.selectedRow(inComponent: component)
                let currentValue = column.values[max(currentRow, 0) % column.values.count]
                if currentValue != column.selection.wrappedValue || currentRow < 0 {
                    let index = column.values.firstIndex(of: column.selection.wrappedValue) ?? 0
                    picker.selectRow(midpoint(for: column) + index, inComponent: component, animated: animated)
                }
            }
        }

        private func recenter(_ picker: UIPickerView, component: Int, row: Int) {
            let column = columns[component]
            let count = column.values.count
            let cycle = row / count
            guard cycle < 40 || cycle > loops - 40 else { return }
            picker.selectRow(midpoint(for: column) + (row % count), inComponent: component, animated: false)
        }

        private func midpoint(for column: LoopingWheelColumn) -> Int {
            (loops / 2) * column.values.count
        }
    }
}

private struct GlowOrb: View {
    var size: CGFloat = 64

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.18, green: 0.52, blue: 0.96))
                .frame(width: size, height: size)

            Image("ph-flag")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: size * 0.38, height: size * 0.38)
                .foregroundStyle(.white)
        }
        .frame(width: size, height: size)
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: proposal, subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: .unspecified
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        let maxWidth = proposal.width ?? .infinity
        var rows: [[(index: Int, size: CGSize)]] = [[]]
        var rowWidths: [CGFloat] = [0]
        var rowHeights: [CGFloat] = [0]

        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let currentWidth = rowWidths[rowWidths.count - 1]
            let nextWidth = currentWidth == 0 ? size.width : currentWidth + spacing + size.width
            if currentWidth > 0, nextWidth > maxWidth {
                rows.append([])
                rowWidths.append(0)
                rowHeights.append(0)
            }
            let row = rows.count - 1
            let used = rowWidths[row]
            rowWidths[row] = used == 0 ? size.width : used + spacing + size.width
            rowHeights[row] = max(rowHeights[row], size.height)
            rows[row].append((index, size))
        }

        let contentWidth = min(maxWidth, rowWidths.max() ?? 0)
        var origins = Array(repeating: CGPoint.zero, count: subviews.count)
        var y: CGFloat = 0
        for rowIndex in rows.indices {
            var x = max(0, (contentWidth - rowWidths[rowIndex]) / 2)
            for item in rows[rowIndex] {
                origins[item.index] = CGPoint(x: x, y: y + (rowHeights[rowIndex] - item.size.height) / 2)
                x += item.size.width + spacing
            }
            y += rowHeights[rowIndex] + spacing
        }

        let height = max(0, y - spacing)
        return (CGSize(width: contentWidth.isFinite ? contentWidth : (rowWidths.max() ?? 0), height: height), origins)
    }
}
