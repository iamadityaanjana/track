import SwiftUI

struct DayView: View {
    @Environment(TaskStore.self) private var store

    let date: Date
    let onClose: () -> Void

    @State private var editor: TaskEditor?
    @State private var editorHeight: CGFloat = 320
    @State private var taskPendingDelete: TrackTask?
    @State private var swipedTaskID: UUID?

    private let blue = Color(red: 0.18, green: 0.52, blue: 0.96)
    private let ink = Color(red: 0.10, green: 0.12, blue: 0.16)

    private var tasks: [TrackTask] {
        store.tasks(on: date)
    }

    private var dateTitle: String {
        let day = date.formatted(.dateTime.day())
        let month = date.formatted(.dateTime.month(.abbreviated))
        let weekday = date.formatted(.dateTime.weekday(.wide))
        return "\(day) \(month), \(weekday)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 18)

            if tasks.isEmpty {
                Spacer()
                VStack(spacing: 8) {
                    Text("Nothing planned")
                        .font(AppFont.semibold(20))
                        .foregroundStyle(ink)
                    Text("Add a task for this day.")
                        .font(AppFont.regular(15))
                        .foregroundStyle(ink.opacity(0.48))
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 18) {
                            ForEach(DayPeriod.allCases) { period in
                                let items = tasks.filter { DayPeriod.of($0.start(on: date)) == period }
                                if !items.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text(period.title)
                                            .font(AppFont.medium(15))
                                            .foregroundStyle(ink.opacity(0.42))

                                        VStack(spacing: 8) {
                                            ForEach(items) { task in
                                                DayTaskRow(
                                                    task: task,
                                                    day: date,
                                                    moment: task.moment(on: date, now: context.date),
                                                    isOpen: swipedTaskID == task.id,
                                                    onTap: {
                                                        if swipedTaskID == task.id {
                                                            swipedTaskID = nil
                                                        } else {
                                                            editor = .edit(task)
                                                        }
                                                    },
                                                    onSwipe: { open in
                                                        swipedTaskID = open ? task.id : (swipedTaskID == task.id ? nil : swipedTaskID)
                                                    },
                                                    onDelete: {
                                                        swipedTaskID = nil
                                                        taskPendingDelete = task
                                                    }
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .padding(16)
                        .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .padding(.horizontal, 18)
                        .padding(.bottom, 12)
                    }
                }
            }

            Button {
                editor = .add
            } label: {
                Text("Add Task")
                    .font(AppFont.semibold(16))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .liquidGlass(in: Capsule(), tint: blue, interactive: true)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background(TrackBackground())
        .sheet(item: $editor) { item in
            AddTaskView(date: date, task: item.task, sheetHeight: $editorHeight) {
                editor = nil
            }
            .presentationDetents([.height(editorHeight)])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
            .presentationBackground(Color(.systemGroupedBackground))
        }
        .confirmationDialog(
            deleteTitle,
            isPresented: Binding(
                get: { taskPendingDelete != nil },
                set: { if !$0 { taskPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if taskPendingDelete?.repeatRule != .never {
                Button("Delete This Day Only", role: .destructive) {
                    if let task = taskPendingDelete {
                        store.delete(task, on: date, allOccurrences: false)
                    }
                    taskPendingDelete = nil
                }
                Button("Delete All Occurrences", role: .destructive) {
                    if let task = taskPendingDelete {
                        store.delete(task, on: date, allOccurrences: true)
                    }
                    taskPendingDelete = nil
                }
            } else {
                Button("Delete", role: .destructive) {
                    if let task = taskPendingDelete {
                        store.delete(task)
                    }
                    taskPendingDelete = nil
                }
            }
            Button("Cancel", role: .cancel) {
                taskPendingDelete = nil
            }
        }
    }

    private var deleteTitle: String {
        if taskPendingDelete?.repeatRule != .never {
            return "Delete repeating task?"
        }
        return "Delete this task?"
    }

    private var header: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(AppFont.regular(18))
                    .foregroundStyle(ink)
                    .frame(width: 40, height: 40)
                    .liquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Spacer()

            Text(dateTitle)
                .font(AppFont.medium(16))
                .foregroundStyle(ink)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 18)
                .padding(.vertical, 10)
                .background(
                    LinearGradient(
                        colors: [
                            Color(red: 0.45, green: 0.78, blue: 0.98),
                            Color(red: 0.78, green: 0.90, blue: 0.99)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    in: Capsule()
                )

            Spacer()

            Button {
                editor = .add
            } label: {
                Image(systemName: "plus")
                    .font(AppFont.regular(20))
                    .foregroundStyle(ink)
                    .frame(width: 40, height: 40)
                    .liquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
        }
    }
}

private enum TaskEditor: Identifiable {
    case add
    case edit(TrackTask)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let task): task.id.uuidString
        }
    }

    var task: TrackTask? {
        switch self {
        case .add: nil
        case .edit(let task): task
        }
    }
}

private struct DayTaskRow: View {
    let task: TrackTask
    let day: Date
    let moment: TaskMoment
    let isOpen: Bool
    let onTap: () -> Void
    let onSwipe: (Bool) -> Void
    let onDelete: () -> Void

    @State private var offset: CGFloat = 0

    private let ink = Color(red: 0.10, green: 0.12, blue: 0.16)
    private let deleteWidth: CGFloat = 84

    var body: some View {
        ZStack(alignment: .trailing) {
            Button(action: onDelete) {
                Text("Delete")
                    .font(AppFont.semibold(14))
                    .foregroundStyle(.white)
                    .frame(width: deleteWidth)
                    .frame(maxHeight: .infinity)
                    .background(Color(red: 0.90, green: 0.28, blue: 0.28))
            }
            .buttonStyle(.plain)
            .opacity(offset < -10 ? 1 : 0)

            HStack(spacing: 14) {
                PhosphorImage(icon: task.icon, size: 22)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 4) {
                    Text(task.title)
                        .font(AppFont.semibold(17))
                        .foregroundStyle(ink)
                        .lineLimit(1)
                    Text(task.plannedText(on: day))
                        .font(AppFont.regular(14))
                        .foregroundStyle(ink.opacity(0.42))
                    if task.repeatRule != .never {
                        Text(task.repeatRule.title)
                            .font(AppFont.medium(12))
                            .foregroundStyle(ink.opacity(0.42))
                    }
                }

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .font(AppFont.semibold(13))
                    .foregroundStyle(ink.opacity(0.28))
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay {
                if moment == .past {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color(white: 0.92), lineWidth: 1)
                } else {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(
                            moment == .current
                                ? Color(red: 0.22, green: 0.72, blue: 0.38)
                                : Color(red: 0.45, green: 0.78, blue: 0.98),
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])
                        )
                }
            }
            .offset(x: offset)
            .gesture(
                DragGesture(minimumDistance: 18)
                    .onChanged { value in
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        let start = isOpen ? -deleteWidth : 0
                        offset = min(0, max(-deleteWidth, start + value.translation.width))
                    }
                    .onEnded { value in
                        let shouldOpen = offset < -deleteWidth / 2 || value.predictedEndTranslation.width < -deleteWidth
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                            offset = shouldOpen ? -deleteWidth : 0
                        }
                        onSwipe(shouldOpen)
                    }
            )
            .onTapGesture(perform: onTap)
        }
        .onChange(of: isOpen) { _, open in
            withAnimation(.spring(response: 0.32, dampingFraction: 0.86)) {
                offset = open ? -deleteWidth : 0
            }
        }
        .onAppear {
            offset = isOpen ? -deleteWidth : 0
        }
    }
}
