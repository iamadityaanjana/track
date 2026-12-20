import SwiftUI

enum AppTab: CaseIterable {
    case home, calendar, progress, coach, settings

    var icon: String {
        switch self {
        case .home: "house"
        case .calendar: "calendar"
        case .progress: "chart.bar"
        case .coach: "sparkles"
        case .settings: "gearshape"
        }
    }

    var title: String {
        switch self {
        case .home: "Home"
        case .calendar: "Calendar"
        case .progress: "Progress"
        case .coach: "Coach"
        case .settings: "Settings"
        }
    }
}

struct ContentView: View {
    @Environment(AthleteStore.self) private var athlete
    @Environment(ChatStore.self) private var chatStore
    @Environment(PlanGenerator.self) private var generator
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = .home
    @State private var coach = PlanCoach()

    private let ink = Color(red: 0.07, green: 0.18, blue: 0.28)
    private let blue = Color(red: 0.18, green: 0.48, blue: 0.78)

    var body: some View {
        Group {
            if athlete.needsOnboarding {
                OnboardingView()
            } else {
                screen
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .overlay(alignment: .bottom) {
                        if tab != .coach {
                            menuBar
                                .padding(.horizontal, 18)
                                .padding(.bottom, 6)
                        }
                    }
            }
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if oldPhase == .background && newPhase != .background && !athlete.needsOnboarding {
                tab = .home
            }
        }
    }

    @ViewBuilder
    private var screen: some View {
        switch tab {
        case .home:
            MainView()
        case .calendar:
            CalendarView()
        case .progress:
            ProgressDashboard()
        case .coach:
            PlanChatView(
                coach: coach,
                generator: generator,
                onClose: { switchTab(.home) },
                onOpenCalendar: { switchTab(.calendar) }
            )
        case .settings:
            SettingsView()
        }
    }

    private var menuBar: some View {
        GlassGroup(spacing: 12) {
          HStack(spacing: 12) {
            HStack(spacing: 0) {
                ForEach(AppTab.allCases.filter { $0 != .coach }, id: \.self) { item in
                    Button {
                        switchTab(item)
                    } label: {
                        VStack(spacing: 4) {
                            Image(systemName: item.icon)
                                .font(AppFont.semibold(19))
                            Text(item.title)
                                .font(AppFont.medium(11))
                        }
                        .foregroundStyle(tab == item ? blue : ink.opacity(0.7))
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 64)
            .liquidGlass(in: Capsule(), interactive: true)
            .overlay(Capsule().stroke(.white.opacity(0.7), lineWidth: 1))
            .shadow(color: .black.opacity(0.10), radius: 18, y: 8)

            Button {
                switchTab(.coach)
            } label: {
                Image(systemName: "sparkles")
                    .font(AppFont.semibold(22))
                    .foregroundStyle(.white)
                    .frame(width: 64, height: 64)
                    .liquidGlass(in: Circle(), tint: ink.opacity(0.85), interactive: true)
                    .overlay(Circle().stroke(.white.opacity(0.5), lineWidth: 1))
                    .contentShape(Circle())
                    .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Coach")
          }
        }
        .contentShape(Rectangle())
    }

    private func switchTab(_ next: AppTab) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            if next == .coach {
                coach.attach(chatStore)
                coach.startNewChat()
            }
            tab = next
        }
    }
}

/// Space kept clear above the floating menu bar.
let menuBarClearance: CGFloat = 84

#Preview {
    ContentView()
        .environment(TaskStore())
        .environment(AthleteStore())
        .environment(PlanStore())
        .environment(AISettingsStore())
        .environment(ChatStore())
        .environment(PlanGenerator())
        .environment(ActivityStore())
        .environment(HealthStore())
        .preferredColorScheme(.light)
}
