import SwiftUI

struct DayView: View {
    @Environment(TaskStore.self) private var store

    let date: Date
    let onClose: () -> Void

    @State private var showingAddTask = false

    private let calendar = Calendar.current

    private var tasks: [TrackTask] {
        store.tasks(on: date)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 22)

            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(calendar.component(.day, from: date))")
                    .font(.system(size: 72, weight: .thin))
                    .foregroundStyle(.white)
                Text(date.formatted(.dateTime.weekday(.wide)))
                    .font(.system(size: 17))
                    .foregroundStyle(Color(white: 0.45))
            }
            .padding(.horizontal, 22)
            .padding(.bottom, 18)

            if tasks.isEmpty {
                Spacer()
                Text("No Events")
                    .font(.system(size: 16))
                    .foregroundStyle(Color(white: 0.4))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(tasks) { task in
                            DayTaskRow(task: task)
                                .contextMenu {
                                    Button("Delete", role: .destructive) {
                                        store.delete(task)
                                    }
                                }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 20)
                }
            }

            Button {
                showingAddTask = true
            } label: {
                Text("Add Task")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(Color.white, in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
        }
        .fullScreenCover(isPresented: $showingAddTask) {
            AddTaskView(date: date)
        }
    }

    private var header: some View {
        HStack {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 18, weight: .light))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 8) {
                Circle()
                    .fill(Color.black)
                    .frame(width: 7, height: 7)
                Text(date.formatted(.dateTime.month(.wide)))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.black)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(Color.white, in: Capsule())

            Spacer()

            Button {
                showingAddTask = true
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .light))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
        }
    }
}

private struct DayTaskRow: View {
    let task: TrackTask

    var body: some View {
        HStack(spacing: 14) {
            PhosphorImage(icon: task.icon, size: 22)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .font(.system(size: 17))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                if task.repeatRule != .never {
                    Text(task.repeatRule.title)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(white: 0.42))
                }
            }

            Spacer(minLength: 8)

            Text(task.timeText)
                .font(.system(size: 15))
                .monospacedDigit()
                .foregroundStyle(Color(white: 0.62))
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(white: 0.12))
                .frame(height: 1)
                .padding(.leading, 42)
        }
        .contentShape(Rectangle())
    }
}
