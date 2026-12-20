import SwiftUI

private enum CalendarScreen {
    case days
    case months
    case day(Date)
}

private let tileSpacing: CGFloat = 8
private let tileRadius: CGFloat = 26
private let taskPillSpacing: CGFloat = 4
private let taskPillGap: CGFloat = 5
private let taskPillHeight: CGFloat = 36
private let tileHeight: CGFloat = taskPillHeight * 4 + taskPillGap * 2 + taskPillSpacing * 3
private let tilePitch: CGFloat = tileHeight + tileSpacing
private let taskPillRadius: CGFloat = 8
private let taskPillOuterRadius: CGFloat = tileRadius - taskPillGap
private let highlightLiftFraction: CGFloat = 0.12

struct CalendarView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase


    @State private var screen: CalendarScreen = .days
    @State private var days: [Date]
    @State private var months: [Date]
    @State private var centeredDay: Date?
    @State private var centeredMonth: Date?
    @State private var lastSelectedDay: Date
    @State private var lastSelectedMonth: Date
    @State private var dayDrag: CGFloat = 0
    @State private var monthDrag: CGFloat = 0
    @State private var screenWidth: CGFloat = 390
    @State private var lockedDaysViewportHeight: CGFloat = 0
    @State private var dayScroll = ScrollPosition()
    @State private var monthScroll = ScrollPosition()
    @State private var dayOffset: CGFloat = 0
    @State private var monthOffset: CGFloat = 0

    private let calendar = Calendar.current

    init() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let month = calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today
        _days = State(initialValue: Self.makeDayRange(around: today))
        _months = State(initialValue: Self.makeMonthRange(around: month))
        _centeredDay = State(initialValue: today)
        _centeredMonth = State(initialValue: month)
        _lastSelectedDay = State(initialValue: today)
        _lastSelectedMonth = State(initialValue: month)
    }

    private var monthTitle: String {
        (centeredDay ?? lastSelectedDay).formatted(.dateTime.month(.wide))
    }

    private var yearTitle: String {
        (centeredMonth ?? lastSelectedMonth).formatted(.dateTime.year())
    }

    var body: some View {
        ZStack {
            Color.white.ignoresSafeArea()

            daysScreen
                .overlay(alignment: .bottomTrailing) {
                    if case .days = screen { todayButton }
                }
                .offset(x: backgroundOffset)
                .overlay {
                    Color.black.opacity(backgroundDim * 0.18)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
                .allowsHitTesting({
                    if case .days = screen { return true }
                    return false
                }())

            if case .months = screen {
                monthsScreen
                    .overlay(alignment: .bottomTrailing) { todayButton }
                    .background(Color.white)
                    .offset(x: monthDrag)
                    .shadow(color: .black.opacity(0.12), radius: 16, x: -8, y: 0)
                    .simultaneousGesture(popGesture(offset: $monthDrag) {
                        returnToDays(animated: false)
                    })
                    .transition(.move(edge: .trailing))
            }

            if case .day(let date) = screen {
                DayView(date: date) {
                    returnFromDay()
                }
                .background(Color.white)
                .offset(x: dayDrag)
                .shadow(color: .black.opacity(0.12), radius: 16, x: -8, y: 0)
                .simultaneousGesture(popGesture(offset: $dayDrag) {
                    returnFromDay(animated: false)
                })
                .transition(.move(edge: .trailing))
            }
        }
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { screenWidth = geo.size.width }
                    .onChange(of: geo.size.width) { _, width in
                        screenWidth = width
                    }
            }
        }
        .onAppear {
            showToday(animated: false)
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if oldPhase == .background && newPhase != .background {
                showToday(animated: false)
            }
        }
    }

    private var todayButton: some View {
        Button {
            showToday(animated: true)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.uturn.backward")
                    .font(AppFont.semibold(13))
                Text("Today")
                    .font(AppFont.semibold(15))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(height: 46)
            .liquidGlass(in: Capsule(), tint: .black.opacity(0.82), interactive: true)
            .shadow(color: .black.opacity(0.14), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, menuBarClearance)
    }

    private func showToday(animated: Bool) {
        let today = calendar.startOfDay(for: Date())
        let month = monthStart(today)
        if !days.contains(today) {
            days = Self.makeDayRange(around: today)
        }
        if !months.contains(month) {
            months = Self.makeMonthRange(around: month)
        }
        lastSelectedDay = today
        lastSelectedMonth = month
        centeredMonth = month
        screen = .days
        scrollDay(to: today, animated: animated)
    }

    private var daysScreen: some View {
        VStack(spacing: 0) {
            header(
                title: monthTitle,
                leadingAction: nil,
                onTitleTap: {
                    let month = monthStart(centeredDay ?? lastSelectedDay)
                    lastSelectedMonth = month
                    centeredMonth = month
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.92)) {
                        screen = .months
                    }
                }
            )
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 12)

            GeometryReader { viewport in
                let height = daysViewportHeight(viewport.size.height)
                let grid = CalendarGrid(viewportHeight: height)

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(days, id: \.self) { day in
                            TimelineView(.periodic(from: .now, by: 60)) { context in
                                DayRow(
                                    day: calendar.component(.day, from: day),
                                    weekday: day.formatted(.dateTime.weekday(.abbreviated)).uppercased(),
                                    tasks: store.tasks(on: day),
                                    currentTaskID: currentTaskID(on: day, now: context.date)
                                )
                            }
                            .frame(height: tileHeight)
                            .onTapGesture {
                                tapDay(day)
                            }
                            .frame(height: tilePitch, alignment: .top)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 14)
                    .padding(.top, grid.topPadding)
                    .padding(.bottom, grid.bottomPadding)
                }
                .scrollTargetBehavior(GridSnapBehavior(pitch: tilePitch, count: days.count))
                .scrollPosition($dayScroll)
                .contentMargins(0, for: .automatic)
                .background(alignment: .top) {
                    SelectorBand()
                        .padding(.top, grid.topPadding)
                        .allowsHitTesting(false)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y
                } action: { _, offset in
                    dayOffset = offset
                    updateCenteredDay(from: offset)
                }
                .onChange(of: viewport.size.height) { _, height in
                    if case .days = screen {
                        lockedDaysViewportHeight = height
                        scrollDay(to: centeredDay ?? lastSelectedDay, animated: false)
                    }
                }
                .onAppear {
                    if case .days = screen {
                        lockedDaysViewportHeight = viewport.size.height
                    }
                    scrollDay(to: centeredDay ?? lastSelectedDay, animated: false)
                }
            }
        }
    }

    private var monthsScreen: some View {
        VStack(spacing: 0) {
            header(
                title: yearTitle,
                leadingAction: { returnToDays() } as (() -> Void)?,
                onTitleTap: { returnToDays() }
            )
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 12)

            GeometryReader { viewport in
                let grid = CalendarGrid(viewportHeight: viewport.size.height)

                ScrollView(showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(months, id: \.self) { month in
                            MonthRow(title: month.formatted(.dateTime.month(.wide)))
                                .frame(height: tileHeight)
                                .onTapGesture {
                                    tapMonth(month)
                                }
                                .frame(height: tilePitch, alignment: .top)
                        }
                    }
                    .scrollTargetLayout()
                    .padding(.horizontal, 14)
                    .padding(.top, grid.topPadding)
                    .padding(.bottom, grid.bottomPadding)
                }
                .scrollTargetBehavior(GridSnapBehavior(pitch: tilePitch, count: months.count))
                .scrollPosition($monthScroll)
                .contentMargins(0, for: .automatic)
                .background(alignment: .top) {
                    SelectorBand()
                        .padding(.top, grid.topPadding)
                        .allowsHitTesting(false)
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    geometry.contentOffset.y
                } action: { _, offset in
                    monthOffset = offset
                    updateCenteredMonth(from: offset)
                }
                .onAppear {
                    scrollMonth(to: centeredMonth ?? lastSelectedMonth, animated: false)
                }
                .onChange(of: viewport.size.height) { _, _ in
                    scrollMonth(to: centeredMonth ?? lastSelectedMonth, animated: false)
                }
            }
        }
    }

    private func daysViewportHeight(_ liveHeight: CGFloat) -> CGFloat {
        if case .days = screen { return liveHeight }
        return lockedDaysViewportHeight > 0 ? lockedDaysViewportHeight : liveHeight
    }

    private func updateCenteredDay(from offset: CGFloat) {
        guard !days.isEmpty else { return }
        let index = min(max(Int((offset / tilePitch).rounded()), 0), days.count - 1)
        let day = days[index]
        guard centeredDay != day else { return }
        centeredDay = day
        lastSelectedDay = day
        lastSelectedMonth = monthStart(day)
        expandDaysIfNeeded(around: day)
    }

    private func updateCenteredMonth(from offset: CGFloat) {
        guard !months.isEmpty else { return }
        let index = min(max(Int((offset / tilePitch).rounded()), 0), months.count - 1)
        let month = months[index]
        guard centeredMonth != month else { return }
        centeredMonth = month
        lastSelectedMonth = month
        expandMonthsIfNeeded(around: month)
    }

    private func scrollDay(to day: Date, animated: Bool) {
        guard let index = days.firstIndex(where: { calendar.isDate($0, inSameDayAs: day) }) else { return }
        let y = CGFloat(index) * tilePitch
        centeredDay = days[index]
        lastSelectedDay = days[index]
        if animated {
            withAnimation(.snappy) { dayScroll.scrollTo(y: y) }
        } else {
            dayScroll.scrollTo(y: y)
        }
        dayOffset = y
    }

    private func scrollMonth(to month: Date, animated: Bool) {
        guard let index = months.firstIndex(where: { calendar.isDate($0, equalTo: month, toGranularity: .month) }) else { return }
        let y = CGFloat(index) * tilePitch
        centeredMonth = months[index]
        lastSelectedMonth = months[index]
        if animated {
            withAnimation(.snappy) { monthScroll.scrollTo(y: y) }
        } else {
            monthScroll.scrollTo(y: y)
        }
        monthOffset = y
    }

    private func header(
        title: String,
        leadingAction: (() -> Void)?,
        onTitleTap: @escaping () -> Void
    ) -> some View {
        HStack {
            Button(action: { leadingAction?() }) {
                Image(systemName: "chevron.left")
                    .font(AppFont.regular(18))
                    .foregroundStyle(.black)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            .opacity(leadingAction == nil ? 0 : 1)
            .disabled(leadingAction == nil)

            Spacer()

            Button(action: onTitleTap) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.white)
                        .frame(width: 7, height: 7)
                    Text(title)
                        .font(AppFont.medium(16))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: title)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 10)
                .liquidGlass(in: Capsule(), tint: .black.opacity(0.82), interactive: true)
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: {}) {
                VStack(spacing: 7) {
                    Capsule().fill(.black).frame(width: 26, height: 1.5)
                    Capsule().fill(.black).frame(width: 26, height: 1.5)
                }
                .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
    }

    private func tapDay(_ day: Date) {
        lastSelectedDay = day
        dayDrag = 0
        withAnimation(.spring(response: 0.35, dampingFraction: 0.92)) {
            screen = .day(day)
        }
    }

    private func tapMonth(_ month: Date) {
        if let centeredMonth, calendar.isDate(centeredMonth, equalTo: month, toGranularity: .month) {
            open(month: month)
        } else {
            scrollMonth(to: month, animated: true)
        }
    }

    private var backgroundOffset: CGFloat {
        let progress = popProgress
        return -screenWidth * 0.28 * (1 - progress)
    }

    private var backgroundDim: CGFloat {
        switch screen {
        case .days: 0
        case .months, .day(_): 0.28 * (1 - popProgress)
        }
    }

    private var popProgress: CGFloat {
        let drag: CGFloat
        switch screen {
        case .days: return 1
        case .months: drag = monthDrag
        case .day(_): drag = dayDrag
        }
        return min(max(drag / max(screenWidth, 1), 0), 1)
    }

    private func popGesture(offset: Binding<CGFloat>, onClose: @escaping () -> Void) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .local)
            .onChanged { value in
                guard value.startLocation.x < 44 else { return }
                guard abs(value.translation.height) < abs(value.translation.width) else { return }
                offset.wrappedValue = max(value.translation.width, 0)
            }
            .onEnded { value in
                let shouldClose = value.startLocation.x < 44
                    && (value.translation.width > screenWidth * 0.28 || value.predictedEndTranslation.width > screenWidth * 0.45)
                    && abs(value.translation.height) < 120
                if shouldClose {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.92)) {
                        offset.wrappedValue = screenWidth
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) {
                        onClose()
                    }
                } else {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.92)) {
                        offset.wrappedValue = 0
                    }
                }
            }
    }

    private func returnToDays(animated: Bool = true) {
        setScreen(.days, animated: animated)
        DispatchQueue.main.async {
            monthDrag = 0
            scrollDay(to: lastSelectedDay, animated: false)
        }
    }

    private func returnFromDay(animated: Bool = true) {
        let day = lastSelectedDay
        setScreen(.days, animated: animated)
        DispatchQueue.main.async {
            dayDrag = 0
            scrollDay(to: day, animated: false)
        }
    }

    private func setScreen(_ newScreen: CalendarScreen, animated: Bool) {
        if animated {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.92)) {
                screen = newScreen
            }
        } else {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) {
                screen = newScreen
            }
        }
    }

    private func open(month: Date) {
        lastSelectedMonth = month
        let today = calendar.startOfDay(for: Date())
        let target = calendar.isDate(today, equalTo: month, toGranularity: .month) ? today : month
        if !days.contains(target) {
            days = Self.makeDayRange(around: target)
        }
        lastSelectedDay = target
        centeredDay = target
        screen = .days
        DispatchQueue.main.async {
            scrollDay(to: target, animated: false)
        }
    }

    private func currentTaskID(on day: Date, now: Date) -> UUID? {
        guard calendar.isDateInToday(day) else { return nil }
        let dayTasks = store.tasks(on: day)
        let started = dayTasks.filter { timeOnDay($0.time, day: day) <= now }
        return started.last?.id ?? dayTasks.first?.id
    }

    private func timeOnDay(_ time: Date, day: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    private func monthStart(_ date: Date) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }

    private static func makeDayRange(around date: Date) -> [Date] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .day, value: -900, to: date) ?? date
        return (0..<1800).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    private static func makeMonthRange(around date: Date) -> [Date] {
        let calendar = Calendar.current
        let start = calendar.date(byAdding: .month, value: -120, to: date) ?? date
        return (0..<240).compactMap { calendar.date(byAdding: .month, value: $0, to: start) }
    }

    private func expandDaysIfNeeded(around day: Date) {
        guard let first = days.first, let last = days.last else { return }
        if (calendar.dateComponents([.day], from: day, to: last).day ?? 0) < 60 {
            days.append(contentsOf: (1...365).compactMap { calendar.date(byAdding: .day, value: $0, to: last) })
        }
        if (calendar.dateComponents([.day], from: first, to: day).day ?? 0) < 60 {
            let added = 365
            days.insert(contentsOf: (1...added).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: first) }, at: 0)
            let y = dayOffset + CGFloat(added) * tilePitch
            dayScroll.scrollTo(y: y)
            dayOffset = y
        }
    }

    private func expandMonthsIfNeeded(around month: Date) {
        guard let first = months.first, let last = months.last else { return }
        if (calendar.dateComponents([.month], from: month, to: last).month ?? 0) < 12 {
            months.append(contentsOf: (1...60).compactMap { calendar.date(byAdding: .month, value: $0, to: last) })
        }
        if (calendar.dateComponents([.month], from: first, to: month).month ?? 0) < 12 {
            let added = 60
            months.insert(contentsOf: (1...added).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: first) }, at: 0)
            let y = monthOffset + CGFloat(added) * tilePitch
            monthScroll.scrollTo(y: y)
            monthOffset = y
        }
    }
}

private struct CalendarGrid {
    let viewportHeight: CGFloat

    var highlightMid: CGFloat {
        viewportHeight * (0.5 - highlightLiftFraction)
    }

    var topPadding: CGFloat {
        max(highlightMid - tileHeight / 2, 0)
    }

    var bottomPadding: CGFloat {
        max(viewportHeight - highlightMid - tileHeight / 2, 0)
    }
}

private struct GridSnapBehavior: ScrollTargetBehavior {
    let pitch: CGFloat
    let count: Int

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let maxIndex = CGFloat(max(count - 1, 0))
        let index = min(max((target.rect.minY / pitch).rounded(), 0), maxIndex)
        target.rect.origin.y = index * pitch
    }
}

private struct SelectorBand: View {
    var body: some View {
        RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [
                        Color(red: 0.45, green: 0.78, blue: 0.98),
                        Color(red: 0.72, green: 0.88, blue: 0.99),
                        Color(red: 0.90, green: 0.95, blue: 1.0)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .frame(height: tileHeight)
            .padding(.horizontal, 14)
            .allowsHitTesting(false)
    }
}

private struct TileFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .frame(height: tileHeight)
            .overlay(
                RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                    .stroke(Color(white: 0.90), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: tileRadius, style: .continuous))
            .contentShape(Rectangle())
    }
}

private struct FocusedText: View {
    let text: String
    let size: CGFloat

    @State private var focus: Double = 0

    var body: some View {
        let range = tileHeight + tileSpacing
        Text(text)
            .font(VariableWeightFont.font(size: size, focus: focus))
            .foregroundStyle(Color(white: 0.62 - 0.62 * focus))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .onGeometryChange(for: Double.self) { proxy in
                let frame = proxy.frame(in: .scrollView(axis: .vertical))
                let height = proxy.bounds(of: .scrollView(axis: .vertical))?.height ?? 0
                let highlightMid = height * (0.5 - highlightLiftFraction)
                let distance = abs(frame.midY - highlightMid)
                let value = max(0, 1 - distance / range)
                return (value * 40).rounded() / 40
            } action: { newValue in
                focus = newValue
            }
    }
}

private enum VariableWeightFont {
    private static let weightAxis = 2003265652
    private static let thinWeight = 250.0
    private static let boldWeight = 600.0
    private static var cache: [String: Font] = [:]

    static func font(size: CGFloat, focus: Double) -> Font {
        let weight = (thinWeight + (boldWeight - thinWeight) * focus).rounded()
        let key = "\(size)-\(weight)"
        if let cached = cache[key] { return cached }

        let base = UIFont.systemFont(ofSize: size)
        let variation = UIFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String)
        let descriptor = base.fontDescriptor.addingAttributes([variation: [weightAxis: weight]])
        let font = Font(UIFont(descriptor: descriptor, size: size))
        cache[key] = font
        return font
    }
}

private let visibleTaskLimit = 4

private struct DayRow: View {
    let day: Int
    let weekday: String
    let tasks: [TrackTask]
    let currentTaskID: UUID?

    private var windowStart: Int {
        guard tasks.count > visibleTaskLimit,
              let current = tasks.firstIndex(where: { $0.id == currentTaskID }) else { return 0 }
        return min(current, tasks.count - visibleTaskLimit)
    }

    private var visibleTasks: [TrackTask] {
        Array(tasks.dropFirst(windowStart).prefix(visibleTaskLimit))
    }

    private var currentIndex: Int? {
        visibleTasks.firstIndex { $0.id == currentTaskID }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                FocusedText(text: "\(day)", size: 72)
                Text(weekday)
                    .font(AppFont.medium(13))
                    .foregroundStyle(Color(white: 0.55))
                    .padding(.leading, 4)
                    .offset(y: -6)
            }
            .frame(width: 110, alignment: .leading)
            .frame(maxHeight: .infinity)

            if tasks.isEmpty {
                HStack(spacing: 12) {
                    Circle()
                        .fill(Color(white: 0.88))
                        .frame(width: 22, height: 22)
                    Text("No Events")
                        .font(AppFont.regular(15))
                        .foregroundStyle(Color(white: 0.45))
                }
                .frame(maxWidth: .infinity)
            } else {
                VStack(alignment: .trailing, spacing: taskPillSpacing) {
                    ForEach(Array(visibleTasks.enumerated()), id: \.element.id) { index, task in
                        TaskRow(
                            task: task,
                            isPast: currentIndex.map { index < $0 } ?? false,
                            isCurrent: index == currentIndex,
                            roundsTopTrailing: index == 0,
                            roundsBottomTrailing: index == visibleTasks.count - 1 && visibleTasks.count == visibleTaskLimit
                        )
                        .frame(height: taskPillHeight)
                    }
                }
                .padding(taskPillGap)
                .frame(maxWidth: .infinity, minHeight: tileHeight, maxHeight: tileHeight, alignment: .top)
            }
        }
        .padding(.leading, 20)
        .frame(height: tileHeight, alignment: .top)
        .modifier(TileFrame())
    }
}

private struct MonthRow: View {
    let title: String

    var body: some View {
        FocusedText(text: title, size: 64)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .modifier(TileFrame())
    }
}

struct TaskRow: View {
    let task: TrackTask
    var isPast: Bool = false
    var isCurrent: Bool = false
    var roundsTopTrailing: Bool = false
    var roundsBottomTrailing: Bool = false

    var body: some View {
        HStack(spacing: 8) {
            PhosphorImage(icon: task.icon, size: 16)

            Text(task.title)
                .font(AppFont.medium(15))
                .foregroundStyle(Color(white: 0.12))
                .lineLimit(1)

            Spacer(minLength: 6)

            Text(task.timeText)
                .font(AppFont.regular(13))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.38))
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: taskPillHeight)
        .background(
            UnevenRoundedRectangle(
                topLeadingRadius: taskPillRadius,
                bottomLeadingRadius: taskPillRadius,
                bottomTrailingRadius: roundsBottomTrailing ? taskPillOuterRadius : taskPillRadius,
                topTrailingRadius: roundsTopTrailing ? taskPillOuterRadius : taskPillRadius,
                style: .continuous
            )
            .fill(Color(white: 0.985))
            .overlay(
                UnevenRoundedRectangle(
                    topLeadingRadius: taskPillRadius,
                    bottomLeadingRadius: taskPillRadius,
                    bottomTrailingRadius: roundsBottomTrailing ? taskPillOuterRadius : taskPillRadius,
                    topTrailingRadius: roundsTopTrailing ? taskPillOuterRadius : taskPillRadius,
                    style: .continuous
                )
                .stroke(Color(white: 0.90), lineWidth: 1)
            )
        )
        .padding(.leading, isCurrent ? 0 : 12)
        .padding(.trailing, isCurrent ? 12 : 0)
        .overlay(alignment: .trailing) {
            if isCurrent {
                Circle()
                    .fill(Color(white: 0.28))
                    .frame(width: 5, height: 5)
                    .padding(.trailing, 3)
            }
        }
        .opacity(isPast ? 0.35 : 1)
    }
}

#Preview {
    CalendarView()
        .environment(TaskStore())
        .preferredColorScheme(.light)
}
