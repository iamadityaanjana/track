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
    @State private var dayAlignment: CGFloat = 0
    @State private var monthAlignment: CGFloat = 0
    @State private var dayAlignmentPasses = 0
    @State private var monthAlignmentPasses = 0
    @State private var dayDrag: CGFloat = 0
    @State private var monthDrag: CGFloat = 0
    @State private var screenWidth: CGFloat = 390
    @State private var lockedDaysViewportHeight: CGFloat = 0
    @State private var dayTileMids: [Date: CGFloat] = [:]
    @State private var monthTileMids: [Date: CGFloat] = [:]
    @State private var daysHighlightMid: CGFloat = 0
    @State private var monthsHighlightMid: CGFloat = 0
    @State private var daySnapTarget: Date?
    @State private var monthSnapTarget: Date?

    private var highlightAnchor: UnitPoint {
        UnitPoint(x: 0.5, y: 0.5 - highlightLiftFraction)
    }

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
            Color.black.ignoresSafeArea()

            daysScreen
                .overlay(alignment: .bottomTrailing) {
                    if case .days = screen { todayButton }
                }
                .offset(x: backgroundOffset)
                .overlay {
                    Color.black.opacity(backgroundDim)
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
                    .background(Color.black)
                    .offset(x: monthDrag)
                    .shadow(color: .black.opacity(0.35), radius: 16, x: -8, y: 0)
                    .simultaneousGesture(popGesture(offset: $monthDrag) {
                        returnToDays(animated: false)
                    })
                    .transition(.move(edge: .trailing))
            }

            if case .day(let date) = screen {
                DayView(date: date) {
                    returnFromDay()
                }
                .background(Color.black)
                .offset(x: dayDrag)
                .shadow(color: .black.opacity(0.35), radius: 16, x: -8, y: 0)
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
                    .font(.system(size: 13, weight: .semibold))
                Text("Today")
                    .font(.system(size: 15, weight: .semibold))
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 16)
            .frame(height: 44)
            .background(Color.white, in: Capsule())
            .shadow(color: .black.opacity(0.5), radius: 12, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.trailing, 20)
        .padding(.bottom, 8)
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
        if animated {
            withAnimation(.snappy) { centeredDay = today }
        } else {
            centeredDay = nil
            DispatchQueue.main.async {
                centeredDay = today
            }
        }
    }

    private var daysScreen: some View {
        VStack(spacing: 0) {
            header(
                title: monthTitle,
                leadingAction: {},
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
                let margin = max((height - tileHeight) / 2, 0)
                let lift = height * highlightLiftFraction
                let viewportMid = height / 2 - lift

                ZStack {
                    SelectorBand()
                        .offset(y: -lift)

                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(spacing: tileSpacing) {
                                ForEach(days, id: \.self) { day in
                                    TimelineView(.periodic(from: .now, by: 60)) { context in
                                        DayRow(
                                            day: calendar.component(.day, from: day),
                                            tasks: store.tasks(on: day),
                                            currentTaskID: currentTaskID(on: day, now: context.date)
                                        )
                                    }
                                    .id(day)
                                    .onGeometryChange(for: CGFloat.self) { proxy in
                                        proxy.frame(in: .named("days")).midY
                                    } action: { midY in
                                        dayTileMids[day] = midY
                                        alignDays(tileMidY: midY, viewportMid: viewportMid, day: day)
                                    }
                                    .onTapGesture {
                                        tapDay(day)
                                    }
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal, 14)
                        }
                        .contentMargins(.top, margin - lift - dayAlignment, for: .scrollContent)
                        .contentMargins(.bottom, margin + lift + dayAlignment, for: .scrollContent)
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $centeredDay, anchor: .center)
                        .onScrollPhaseChange { _, phase in
                            if phase == .idle {
                                settleDays()
                            }
                        }
                        .onChange(of: centeredDay) { _, newDay in
                            guard let newDay else { return }
                            lastSelectedDay = newDay
                            lastSelectedMonth = monthStart(newDay)
                            expandDaysIfNeeded(around: newDay)
                        }
                        .onChange(of: daySnapTarget) { _, day in
                            guard let day else { return }
                            proxy.scrollTo(day, anchor: highlightAnchor)
                        }
                    }
                }
                .onChange(of: viewport.size.height) { _, height in
                    if case .days = screen {
                        lockedDaysViewportHeight = height
                    }
                }
                .onAppear {
                    daysHighlightMid = viewportMid
                    if case .days = screen {
                        lockedDaysViewportHeight = viewport.size.height
                    }
                }
                .onChange(of: viewportMid) { _, mid in
                    daysHighlightMid = mid
                }
            }
            .coordinateSpace(name: "days")
        }
    }

    private var monthsScreen: some View {
        VStack(spacing: 0) {
            header(
                title: yearTitle,
                leadingAction: { returnToDays() },
                onTitleTap: { returnToDays() }
            )
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 12)

            GeometryReader { viewport in
                let margin = max((viewport.size.height - tileHeight) / 2, 0)
                let lift = viewport.size.height * highlightLiftFraction
                let viewportMid = viewport.size.height / 2 - lift

                ZStack {
                    SelectorBand()
                        .offset(y: -lift)

                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            LazyVStack(spacing: tileSpacing) {
                                ForEach(months, id: \.self) { month in
                                    MonthRow(title: month.formatted(.dateTime.month(.wide)))
                                        .id(month)
                                        .onGeometryChange(for: CGFloat.self) { proxy in
                                            proxy.frame(in: .named("months")).midY
                                        } action: { midY in
                                            monthTileMids[month] = midY
                                            alignMonths(tileMidY: midY, viewportMid: viewportMid, month: month)
                                        }
                                        .onTapGesture {
                                            tapMonth(month)
                                        }
                                }
                            }
                            .scrollTargetLayout()
                            .padding(.horizontal, 14)
                        }
                        .contentMargins(.top, margin - lift - monthAlignment, for: .scrollContent)
                        .contentMargins(.bottom, margin + lift + monthAlignment, for: .scrollContent)
                        .scrollTargetBehavior(.viewAligned)
                        .scrollPosition(id: $centeredMonth, anchor: .center)
                        .onScrollPhaseChange { _, phase in
                            if phase == .idle {
                                settleMonths()
                            }
                        }
                        .onChange(of: centeredMonth) { _, newMonth in
                            guard let newMonth else { return }
                            lastSelectedMonth = newMonth
                            expandMonthsIfNeeded(around: newMonth)
                        }
                        .onChange(of: monthSnapTarget) { _, month in
                            guard let month else { return }
                            proxy.scrollTo(month, anchor: highlightAnchor)
                        }
                    }
                }
                .onAppear {
                    monthsHighlightMid = viewportMid
                }
                .onChange(of: viewportMid) { _, mid in
                    monthsHighlightMid = mid
                }
            }
            .coordinateSpace(name: "months")
        }
    }

    private func daysViewportHeight(_ liveHeight: CGFloat) -> CGFloat {
        if case .days = screen { return liveHeight }
        return lockedDaysViewportHeight > 0 ? lockedDaysViewportHeight : liveHeight
    }

    private func settleDays() {
        guard case .days = screen, dayDrag == 0, daysHighlightMid > 0 else { return }
        guard let nearest = dayTileMids.min(by: { abs($0.value - daysHighlightMid) < abs($1.value - daysHighlightMid) }) else { return }
        let day = nearest.key
        let delta = nearest.value - daysHighlightMid
        guard abs(delta) > 1 else {
            centeredDay = day
            return
        }
        snapDay(day)
    }

    private func settleMonths() {
        guard case .months = screen, monthDrag == 0, monthsHighlightMid > 0 else { return }
        guard let nearest = monthTileMids.min(by: { abs($0.value - monthsHighlightMid) < abs($1.value - monthsHighlightMid) }) else { return }
        let month = nearest.key
        let delta = nearest.value - monthsHighlightMid
        guard abs(delta) > 1 else {
            centeredMonth = month
            return
        }
        snapMonth(month)
    }

    private func snapDay(_ day: Date) {
        dayAlignmentPasses = 0
        centeredDay = day
        daySnapTarget = nil
        DispatchQueue.main.async {
            daySnapTarget = day
        }
    }

    private func snapMonth(_ month: Date) {
        monthAlignmentPasses = 0
        centeredMonth = month
        monthSnapTarget = nil
        DispatchQueue.main.async {
            monthSnapTarget = month
        }
    }

    private func alignDays(tileMidY: CGFloat, viewportMid: CGFloat, day: Date) {
        guard case .days = screen,
              dayDrag == 0,
              dayAlignmentPasses < 2,
              let centeredDay,
              calendar.isDate(day, inSameDayAs: centeredDay) else { return }
        let delta = tileMidY - viewportMid
        guard abs(delta) < 120 else { return }
        if abs(delta) < 0.5 {
            dayAlignmentPasses = 2
            return
        }
        dayAlignment += delta
        dayAlignmentPasses += 1
    }

    private func alignMonths(tileMidY: CGFloat, viewportMid: CGFloat, month: Date) {
        guard monthAlignmentPasses < 2,
              let centeredMonth,
              calendar.isDate(centeredMonth, equalTo: month, toGranularity: .month) else { return }
        let delta = tileMidY - viewportMid
        guard abs(delta) < 120 else { return }
        if abs(delta) < 0.5 {
            monthAlignmentPasses = 2
            return
        }
        monthAlignment += delta
        monthAlignmentPasses += 1
    }

    private func header(
        title: String,
        leadingAction: @escaping () -> Void,
        onTitleTap: @escaping () -> Void
    ) -> some View {
        HStack {
            Button(action: leadingAction) {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: onTitleTap) {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Color.black)
                        .frame(width: 7, height: 7)
                    Text(title)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(.black)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: title)
                }
                .padding(.horizontal, 30)
                .padding(.vertical, 10)
                .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: {}) {
                VStack(spacing: 7) {
                    Capsule().fill(.white).frame(width: 26, height: 1.5)
                    Capsule().fill(.white).frame(width: 26, height: 1.5)
                }
                .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
    }

    private func tapDay(_ day: Date) {
        if let centeredDay, calendar.isDate(centeredDay, inSameDayAs: day) {
            lastSelectedDay = day
            dayDrag = 0
            withAnimation(.spring(response: 0.35, dampingFraction: 0.92)) {
                screen = .day(day)
            }
        } else {
            snapDay(day)
        }
    }

    private func tapMonth(_ month: Date) {
        if let centeredMonth, calendar.isDate(centeredMonth, equalTo: month, toGranularity: .month) {
            open(month: month)
        } else {
            snapMonth(month)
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
        centeredDay = lastSelectedDay
        setScreen(.days, animated: animated)
        DispatchQueue.main.async {
            monthDrag = 0
        }
    }

    private func returnFromDay(animated: Bool = true) {
        let day = lastSelectedDay
        dayAlignmentPasses = 0
        setScreen(.days, animated: animated)
        DispatchQueue.main.async {
            dayDrag = 0
            snapDay(day)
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
            days.insert(contentsOf: (1...365).reversed().compactMap { calendar.date(byAdding: .day, value: -$0, to: first) }, at: 0)
            recenterDay(day)
        }
    }

    private func expandMonthsIfNeeded(around month: Date) {
        guard let first = months.first, let last = months.last else { return }
        if (calendar.dateComponents([.month], from: month, to: last).month ?? 0) < 12 {
            months.append(contentsOf: (1...60).compactMap { calendar.date(byAdding: .month, value: $0, to: last) })
        }
        if (calendar.dateComponents([.month], from: first, to: month).month ?? 0) < 12 {
            months.insert(contentsOf: (1...60).reversed().compactMap { calendar.date(byAdding: .month, value: -$0, to: first) }, at: 0)
            recenterMonth(month)
        }
    }

    private func recenterDay(_ day: Date) {
        centeredDay = nil
        DispatchQueue.main.async {
            centeredDay = day
        }
    }

    private func recenterMonth(_ month: Date) {
        centeredMonth = nil
        DispatchQueue.main.async {
            centeredMonth = month
        }
    }
}

private struct TileSnapBehavior: ScrollTargetBehavior {
    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let index = (target.rect.minY / tilePitch).rounded()
        let maxIndex = max(((context.contentSize.height - context.containerSize.height) / tilePitch).rounded(), 0)
        target.rect.origin.y = min(max(index, 0), maxIndex) * tilePitch
    }
}

private struct SelectorBand: View {
    var body: some View {
        RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
            .fill(Color(white: 0.085))
            .overlay(
                RoundedRectangle(cornerRadius: tileRadius, style: .continuous)
                    .stroke(Color(white: 0.14), lineWidth: 1)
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
                    .stroke(Color(white: 0.09), lineWidth: 1)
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
            .foregroundStyle(Color(white: 0.45 + 0.55 * focus))
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .onGeometryChange(for: Double.self) { proxy in
                let frame = proxy.frame(in: .scrollView(axis: .vertical))
                let height = proxy.bounds(of: .scrollView(axis: .vertical))?.height ?? 0
                let distance = abs(frame.midY - height / 2)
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
            FocusedText(text: "\(day)", size: 72)
                .frame(width: 110, alignment: .leading)
                .frame(maxHeight: .infinity)

            if tasks.isEmpty {
                HStack(spacing: 12) {
                    Circle()
                        .fill(Color(white: 0.1))
                        .frame(width: 22, height: 22)
                    Text("No Events")
                        .font(.system(size: 15))
                        .foregroundStyle(Color(white: 0.55))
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
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Color(white: 0.94))
                .lineLimit(1)

            Spacer(minLength: 6)

            Text(task.timeText)
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.8))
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
            .fill(Color(white: 0.12))
        )
        .padding(.leading, isCurrent ? 0 : 12)
        .padding(.trailing, isCurrent ? 12 : 0)
        .overlay(alignment: .trailing) {
            if isCurrent {
                Circle()
                    .fill(Color(white: 0.7))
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
        .preferredColorScheme(.dark)
}
