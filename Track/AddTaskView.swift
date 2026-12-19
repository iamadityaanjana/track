import SwiftUI
import UIKit

struct AddTaskView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let date: Date
    var task: TrackTask? = nil
    var onClose: (() -> Void)? = nil

    @State private var title = ""
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var repeatRule: RepeatRule = .never
    @State private var icon = TaskIcon.named("barbell")
    @State private var showingIcons = false
    @State private var showingRepeat = false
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
                .padding(.top, 10)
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
        .presentationDetents([.height(340)])
        .preferredColorScheme(.dark)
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
        .confirmationDialog("Repeat", isPresented: $showingRepeat, titleVisibility: .visible) {
            ForEach(RepeatRule.allCases) { rule in
                Button(rule.shortTitle) {
                    repeatRule = rule
                }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var header: some View {
        HStack {
            Button { close() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 36, height: 36)
                    .background(Color(.tertiarySystemFill), in: Circle())
            }
            .buttonStyle(.plain)

            Spacer()

            Button(action: save) {
                Image(systemName: "checkmark")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 36, height: 36)
                    .background(canSave ? Color.primary : Color.primary.opacity(0.35), in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(!canSave)
        }
    }

    private var titleField: some View {
        HStack(spacing: 10) {
            TextField("", text: $title, prompt: Text("Title").foregroundStyle(.tertiary))
                .font(.system(size: 20))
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
            Button {
                titleFocused = false
                showingRepeat = true
            } label: {
                HStack {
                    Text("Repeat")
                        .foregroundStyle(.primary)
                    Spacer()
                    Text(repeatRule.shortTitle)
                        .foregroundStyle(.secondary)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .frame(height: 48)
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

    private func timeRow(title: String, selection: Binding<Date>) -> some View {
        HStack(spacing: 8) {
            Text(title)
                .foregroundStyle(.primary)
            Spacer(minLength: 8)
            DatePicker("", selection: selection, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
            DatePicker("", selection: selection, displayedComponents: .hourAndMinute)
                .labelsHidden()
                .datePickerStyle(.compact)
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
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
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 16, weight: .semibold))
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
                                .font(.system(size: 13, weight: .medium))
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
                            .font(.system(size: 15))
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
        .preferredColorScheme(.dark)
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
