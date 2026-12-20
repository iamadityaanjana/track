import SwiftUI

@main
struct TrackApp: App {
    @State private var store = TaskStore()
    @State private var athlete = AthleteStore()
    @State private var planStore = PlanStore()
    @State private var aiSettings = AISettingsStore()
    @State private var chatStore = ChatStore()
    @State private var generator = PlanGenerator()
    @State private var activity = ActivityStore()
    @State private var health = HealthStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(athlete)
                .environment(planStore)
                .environment(aiSettings)
                .environment(chatStore)
                .environment(generator)
                .environment(activity)
                .environment(health)
                .environment(\.font, AppFont.regular(17))
                .preferredColorScheme(.light)
        }
    }
}
