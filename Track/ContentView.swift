import SwiftUI

struct ContentView: View {
    var body: some View {
        CalendarView()
    }
}

#Preview {
    ContentView()
        .environment(TaskStore())
        .preferredColorScheme(.dark)
}
