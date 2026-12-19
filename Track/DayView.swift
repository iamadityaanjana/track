import SwiftUI

struct DayView: View {
    @Environment(TaskStore.self) private var store

    let date: Date
    let onClose: () -> Void

    @State private var editor: TaskEditor?
    @State private var taskPendingDelete: TrackTask?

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
                .padding(.bottom, 22)

            if tasks.isEmpty {
                Spacer()
                Text("No Events")
                    .font(.system(size: 16))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                List {
                    ForEach(tasks) { task in
                        DayTaskRow(task: task)
                            .listRowInsets(EdgeInsets(top: 0, leading: 18, bottom: 0, trailing: 18))
                            .listRowBackground(Color(.systemBackground))
                            .listRowSeparator(.hidden)
                            .onTapGesture {
                                editor = .edit(task)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    taskPendingDelete = task
                                } label: {
                                    Text("Delete")
                                }
                            }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
            }

            Button {
                editor = .add
            } label: {
                Text("Add Task")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(.systemBackground))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.primary, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .background(Color(.systemBackground))
        .sheet(item: $editor) { item in
            AddTaskView(date: date, task: item.task) {
                editor = nil
            }
            .presentationDetents([.height(340)])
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
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 8) {
                Circle()
                    .fill(Color(.systemBackground))
                    .frame(width: 7, height: 7)
                Text(dateTitle)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Color(.systemBackground))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .background(Color.primary, in: Capsule())

            Spacer()

            Button {
                editor = .add
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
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

    var body: some View {
        HStack(spacing: 14) {
            PhosphorImage(icon: task.icon, size: 22, tinted: false)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 17))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if task.repeatRule != .never {
                    Text(task.repeatRule.title)
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            Text(task.timeRangeText)
                .font(.system(size: 15))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(.separator))
                .frame(height: 1)
                .padding(.leading, 38)
        }
        .contentShape(Rectangle())
    }
}
