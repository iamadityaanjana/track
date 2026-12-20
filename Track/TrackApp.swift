import SwiftUI

@main
struct TrackApp: App {
    @State private var store = TaskStore()
    @State private var athlete = AthleteStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(athlete)
                .environment(\.font, AppFont.regular(17))
                .preferredColorScheme(.light)
        }
    }
}
