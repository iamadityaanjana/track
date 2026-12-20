import SwiftUI

struct ContentView: View {
    @Environment(AthleteStore.self) private var athlete
    @Environment(\.scenePhase) private var scenePhase
    @State private var showingCalendar = true

    var body: some View {
        Group {
            if athlete.needsOnboarding {
                OnboardingView()
            } else if showingCalendar {
                CalendarView {
                    showingCalendar = false
                }
            } else {
                MainView {
                    showingCalendar = true
                }
            }
        }
        .onChange(of: scenePhase) { oldPhase, newPhase in
            if oldPhase == .background && newPhase != .background && !athlete.needsOnboarding {
                showingCalendar = true
            }
        }
    }
}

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
