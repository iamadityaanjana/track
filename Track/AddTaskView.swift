import SwiftUI
import UIKit

struct AddTaskView: View {
    @Environment(TaskStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let date: Date

    @State private var title = ""
    @State private var time = Date()
    @State private var repeatRule: RepeatRule = .never
    @State private var icon = TaskIcon.named("barbell")
    @State private var showingIcons = false
    @FocusState private var titleFocused: Bool

    private var canSave: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var quickIcons: [TaskIcon] {
        var seen = Set<String>()
        let workout = TaskIcon.sections.first?.icons ?? []
        return (store.recentIcons + workout)
            .filter { seen.insert($0.name).inserted }
            .prefix(10)
            .map { $0 }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                    .padding(.horizontal, 18)
                    .padding(.top, 8)
                    .padding(.bottom, 20)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 28) {
                        nameRow
                        quickIconStrip
                        timeCard
                        repeatChips
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 24)
                }
                .scrollDismissesKeyboard(.interactively)

                saveButton
                    .padding(.horizontal, 18)
                    .padding(.bottom, 12)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { titleFocused = true }
        .sheet(isPresented: $showingIcons) {
            IconPickerView(selection: $icon, recent: store.recentIcons)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Color(white: 0.06))
        }
    }

    private var header: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .background(Color(white: 0.16), in: Circle())
            }
            .buttonStyle(.plain)

            Spacer()

            HStack(spacing: 8) {
                Circle()
                    .fill(Color.black)
                    .frame(width: 7, height: 7)
                Text(date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.black)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(Color.white, in: Capsule())

            Spacer()

            Color.clear.frame(width: 36, height: 36)
        }
    }

    private var nameRow: some View {
        HStack(spacing: 14) {
            Button {
                titleFocused = false
                showingIcons = true
            } label: {
                PhosphorImage(icon: icon, size: 30)
                    .frame(width: 64, height: 64)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 18, height: 18)
                            .background(Color.white, in: Circle())
                            .offset(x: 4, y: 4)
                    }
            }
            .buttonStyle(.plain)

            TextField("", text: $title, prompt: Text("Task name").foregroundStyle(Color(white: 0.3)))
                .font(.system(size: 30, weight: .medium))
                .foregroundStyle(.white)
                .focused($titleFocused)
                .submitLabel(.done)
                .onSubmit { titleFocused = false }
        }
    }

    private var quickIconStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(quickIcons) { option in
                    Button {
                        withAnimation(.snappy) { icon = option }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        IconCell(icon: option, isSelected: option == icon, size: 44)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    titleFocused = false
                    showingIcons = true
                } label: {
                    Text("All")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .stroke(Color(white: 0.2), lineWidth: 1)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(.vertical, 2)
        }
        .scrollClipDisabled()
    }

    private var timeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Time")
            DatePicker("Time", selection: $time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .clipped()
                .background(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Color(white: 0.08))
                )
        }
    }

    private var repeatChips: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel(text: "Repeat")
            HStack(spacing: 8) {
                ForEach(RepeatRule.allCases) { rule in
                    let isSelected = rule == repeatRule
                    Button {
                        withAnimation(.snappy) { repeatRule = rule }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Text(rule.shortTitle)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? .black : Color(white: 0.8))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity)
                            .frame(height: 40)
                            .background(
                                Capsule().fill(isSelected ? Color.white : Color(white: 0.1))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var saveButton: some View {
        Button {
            store.add(title: title, day: date, time: time, repeatRule: repeatRule, icon: icon)
            Haptics.wave()
            dismiss()
        } label: {
            Text("Save")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(Color.white.opacity(canSave ? 1 : 0.35), in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(!canSave)
    }
}

private struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color(white: 0.45))
            .padding(.leading, 4)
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
                    .stroke(isSelected ? Color.white : Color.clear, lineWidth: 1.5)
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
                    .foregroundStyle(.white)
                Spacer()
                Button("Done") { dismiss() }
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 14)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Color(white: 0.45))
                TextField("", text: $query, prompt: Text("Search icons").foregroundStyle(Color(white: 0.4)))
                    .foregroundStyle(.white)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            .padding(.horizontal, 14)
            .frame(height: 42)
            .background(Color(white: 0.12), in: Capsule())
            .padding(.horizontal, 20)
            .padding(.bottom, 10)

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    ForEach(sections) { section in
                        VStack(alignment: .leading, spacing: 10) {
                            SectionLabel(text: section.title)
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
                            .foregroundStyle(Color(white: 0.45))
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
            .scrollDismissesKeyboard(.immediately)
        }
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
