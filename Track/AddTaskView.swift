import SwiftUI
import UIKit

struct AddTaskView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let date: Date
    var task: TrackTask? = nil
    var sheetHeight: Binding<CGFloat>? = nil
    var onClose: (() -> Void)? = nil

    @State private var title = ""
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var repeatRule: RepeatRule = .never
    @State private var icon = TaskIcon.named("dumbbell.fill")
    @State private var showingIcons = false
    @State private var editingTime: EditingTime?
    @State private var didLoad = false
    @FocusState private var titleFocused: Bool

    private let calendar = Calendar.current

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 14)

            VStack(spacing: 16) {
                titleField
                detailsCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .background(Color(.systemGroupedBackground))
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            sheetHeight?.wrappedValue = height
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .preferredColorScheme(.light)
        .onAppear(perform: loadIfNeeded)
        .onChange(of: start) { _, newStart in
            if end <= newStart {
                end = newStart.addingTimeInterval(3600)
            }
        }
        .sheet(isPresented: $showingIcons) {
            IconPickerView(selection: $icon, recent: store.recentIcons)
                .presentationDetents([.height(520)])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(Color(.systemGroupedBackground))
        }
    }

    private var header: some View {
        HStack {
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(AppFont.semibold(15))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .liquidGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: save) {
                Image(systemName: "checkmark")
                    .font(AppFont.bold(16))
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 44, height: 44)
                    .liquidGlass(in: Circle(), tint: canSave ? Color.primary : Color.primary.opacity(0.35), interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
        }
    }

    private var titleField: some View {
        HStack(spacing: 10) {
            TextField("", text: $title, prompt: Text("Title").foregroundStyle(.tertiary))
                .font(AppFont.regular(20))
                .foregroundStyle(.primary)
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit { titleFocused = false }

            Button {
                titleFocused = false
                showingIcons = true
            } label: {
                PhosphorImage(icon: icon, size: 22)
                    .frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var detailsCard: some View {
        VStack(spacing: 0) {
            timeRow(title: "Starts", selection: $start)
            divider
            timeRow(title: "Ends", selection: $end)
            divider
            Menu {
                ForEach(RepeatRule.allCases) { rule in
                    Button {
                        repeatRule = rule
                        titleFocused = false
                    } label: {
                        if repeatRule == rule {
                            Label(rule.title, systemImage: "checkmark")
                        } else {
                            Text(rule.title)
                        }
                    }
                }
            } label: {
                HStack {
                    Text("Repeat")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(repeatRule.shortTitle)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(AppFont.semibold(12))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var divider: some View {
        Rectangle()
            .fill(Color(.separator))
            .frame(height: 1)
            .padding(.leading, 16)
    }

    @ViewBuilder
    private func timeRow(title: String, selection: Binding<Date>) -> some View {
        VStack(spacing: 0) {
        HStack(spacing: 8) {
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            DatePicker("", selection: selection, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
            Button {
                titleFocused = false
                let field: EditingTime = title == "Starts" ? .start : .end
                withAnimation(.snappy) {
                    editingTime = editingTime == field ? nil : field
                }
            } label: {
                Text(selection.wrappedValue.formatted(date: .omitted, time: .shortened))
                    .font(AppFont.medium(15))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Color(.tertiarySystemFill), in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)

        if editingTime == (title == "Starts" ? .start : .end) {
            DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.wheel)
                .frame(maxWidth: .infinity)
                .frame(height: 180)
        }
        }
    }

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        if let task {
            title = task.title
            start = combined(day: task.date, time: task.time)
            end = task.endTime
            repeatRule = task.repeatRule
            icon = task.icon
        } else {
            start = combined(day: date, time: Date())
            end = start.addingTimeInterval(3600)
        }
    }

    private func combined(day: Date, time: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(
            bySettingHour: parts.hour ?? 0,
            minute: parts.minute ?? 0,
            second: 0,
            of: calendar.startOfDay(for: day)
        ) ?? day
    }

    private func save() {
        if let task {
            store.update(task, title: title, start: start, end: end, repeatRule: repeatRule, icon: icon)
        } else {
            store.add(title: title, start: start, end: end, repeatRule: repeatRule, icon: icon)
        }
        Haptics.wave()
        close()
    }

    private func close() {
        titleFocused = false
        if let onClose {
            onClose()
        } else {
            dismiss()
        }
    }
}

private struct IconCell: View {
    let icon: TaskIcon
    let isSelected: Bool
    var size: CGFloat = 48

    var body: some View {
        PhosphorImage(icon: icon, size: size * 0.5)
            .frame(width: size, height: size)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .stroke(isSelected ? Color.primary : Color.clear, lineWidth: 1.5)
            )
    }
}

private struct IconPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selection: TaskIcon
    let recent: [TaskIcon]

    @State private var query = ""

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

    private var sections: [IconSection] {
        let trimmed = query.trimmingCharacters(in: .whitespaces).lowercased()
        if !trimmed.isEmpty {
            let matches = TaskIcon.all.filter { $0.label.contains(trimmed) }
            return [IconSection(title: "Results", icons: matches)]
        }
        let recentSection = recent.isEmpty ? [] : [IconSection(title: "Recent", icons: recent)]
        return recentSection + TaskIcon.sections
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Icons")
                    .font(AppFont.semibold(22))
                    .foregroundStyle(.primary)
                Spacer()
                Button("Done") { dismiss() }
                    .font(AppFont.semibold(16))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 14)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("", text: $query, prompt: Text("Search icons").foregroundStyle(.tertiary))
                    .foregroundStyle(.primary)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.done)
                    .onSubmit {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Color(.secondarySystemGroupedBackground), in: Capsule())
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(section.title)
                                .font(AppFont.medium(13))
                                .foregroundStyle(.secondary)
                                .padding(.leading, 4)
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(section.icons) { option in
                                    Button {
                                        selection = option
                                        UISelectionFeedbackGenerator().selectionChanged()
                                        dismiss()
                                    } label: {
                                        IconCell(icon: option, isSelected: option == selection)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    if sections.allSatisfy({ $0.icons.isEmpty }) {
                        Text("No icons found")
                            .font(AppFont.regular(15))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
        }
        .background(Color(.systemGroupedBackground))
        .preferredColorScheme(.light)
    }
}

private enum EditingTime {
    case start, end
}

struct AppleDurationWheel: UIViewRepresentable {
    @Binding var seconds: Int
    var maximumMinutes: Int = 59

    func makeCoordinator() -> Coordinator {
        Coordinator(seconds: $seconds)
    }

    func makeUIView(context: Context) -> UIDatePicker {
        let picker = UIDatePicker()
        picker.datePickerMode = .countDownTimer
        picker.preferredDatePickerStyle = .wheels
        picker.minuteInterval = 1
        picker.countDownDuration = TimeInterval(max(seconds, 60))
        picker.addTarget(context.coordinator, action: #selector(Coordinator.changed(_:)), for: .valueChanged)
        return picker
    }

    func updateUIView(_ picker: UIDatePicker, context: Context) {
        context.coordinator.seconds = $seconds
        let duration = TimeInterval(max(seconds, 0))
        if abs(picker.countDownDuration - duration) > 0.5 {
            picker.countDownDuration = duration
        }
        _ = maximumMinutes
    }

    final class Coordinator: NSObject {
        var seconds: Binding<Int>

        init(seconds: Binding<Int>) {
            self.seconds = seconds
        }

        @objc func changed(_ picker: UIDatePicker) {
            seconds.wrappedValue = Int(picker.countDownDuration.rounded())
        }
    }
}

enum Haptics {
    static func wave() {
        let steps: [(UIImpactFeedbackGenerator.FeedbackStyle, CGFloat)] = [
            (.soft, 0.5), (.light, 0.7), (.medium, 1), (.light, 0.7), (.soft, 0.5),
        ]
        Task { @MainActor in
            for (style, intensity) in steps {
                UIImpactFeedbackGenerator(style: style).impactOccurred(intensity: intensity)
                try? await Task.sleep(for: .milliseconds(55))
            }
        }
    }
}
