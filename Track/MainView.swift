import SwiftUI

struct MainView: View {
    @Environment(TaskStore.self) private var store

    let onOpenCalendar: () -> Void

    private let calendar = Calendar.current

    private var today: Date {
        calendar.startOfDay(for: Date())
    }

    private var tasks: [TrackTask] {
        store.tasks(on: today)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Track")
                    .font(AppFont.semibold(34))
                    .foregroundStyle(.black)
                Spacer()
                Button(action: onOpenCalendar) {
                    Image(systemName: "calendar")
                        .font(AppFont.medium(18))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Color.black, in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 22)
            .padding(.top, 12)
            .padding(.bottom, 8)

            Text(today.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                .font(AppFont.regular(16))
                .foregroundStyle(Color(white: 0.45))
                .padding(.horizontal, 22)
                .padding(.bottom, 22)

            if tasks.isEmpty {
                Spacer()
                Text("No Events")
                    .font(AppFont.regular(16))
                    .foregroundStyle(Color(white: 0.5))
                    .frame(maxWidth: .infinity)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(tasks) { task in
                            HStack(spacing: 14) {
                                PhosphorImage(icon: task.icon, size: 22, tinted: false)
                                    .frame(width: 24)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(task.title)
                                        .font(AppFont.regular(17))
                                        .foregroundStyle(.black)
                                        .lineLimit(1)
                                    if task.repeatRule != .never {
                                        Text(task.repeatRule.title)
                                            .font(AppFont.regular(13))
                                            .foregroundStyle(Color(white: 0.48))
                                    }
                                }

                                Spacer(minLength: 8)

                                Text(task.timeRangeText)
                                    .font(AppFont.regular(15))
                                    .monospacedDigit()
                                    .foregroundStyle(Color(white: 0.40))
                            }
                            .padding(.vertical, 14)
                            .overlay(alignment: .bottom) {
                                Rectangle()
                                    .fill(Color(white: 0.90))
                                    .frame(height: 1)
                                    .padding(.leading, 38)
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.white.ignoresSafeArea())
    }
}
