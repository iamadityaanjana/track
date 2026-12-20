import SwiftUI

struct PlanChatView: View {
    @Environment(AISettingsStore.self) private var settings
    @Environment(PlanStore.self) private var planStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(AthleteStore.self) private var athlete
    @Environment(ChatStore.self) private var chatStore
    @Environment(ActivityStore.self) private var activity
    @Environment(HealthStore.self) private var health

    @Bindable var coach: PlanCoach
    var generator: PlanGenerator
    var onClose: () -> Void
    var onOpenCalendar: () -> Void

    @State private var draft = ""
    @State private var showingHistory = false
    @State private var showingSettings = false
    @FocusState private var focused: Bool

    private let ink = Color(red: 0.08, green: 0.16, blue: 0.24)

    private let suggestions = [
        "What is today's session?",
        "Make tomorrow a rest day",
        "Move Saturday's long run",
        "How is my race prediction?",
        "Review my last week",
    ]

    var body: some View {
        ZStack(alignment: .leading) {
            chatBody

            if showingHistory {
                Color.black.opacity(0.28)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.easeOut(duration: 0.22)) { showingHistory = false }
                    }

                ChatSidePanel(
                    coach: coach,
                    onNewChat: {
                        coach.startNewChat()
                        withAnimation(.easeOut(duration: 0.22)) { showingHistory = false }
                    },
                    onOpen: { id in
                        coach.openChat(id)
                        withAnimation(.easeOut(duration: 0.22)) { showingHistory = false }
                    },
                    onCalendar: {
                        showingHistory = false
                        onOpenCalendar()
                    },
                    onSettings: {
                        showingHistory = false
                        showingSettings = true
                    }
                )
                .transition(.move(edge: .leading))
            }
        }
        .sheet(isPresented: $showingSettings) { SettingsView() }
    }

    private var chatBody: some View {
        VStack(spacing: 0) {
            HStack {
                Button {
                    withAnimation(.easeOut(duration: 0.22)) { showingHistory = true }
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(AppFont.semibold(16))
                        .foregroundStyle(ink)
                        .frame(width: 40, height: 40)
                        .liquidGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)

                Spacer()
                Text("Plan coach")
                    .font(AppFont.medium(18))
                    .foregroundStyle(Color(white: 0.29))
                Spacer()

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(AppFont.semibold(14))
                        .foregroundStyle(ink)
                        .frame(width: 40, height: 40)
                        .liquidGlass(in: Circle(), interactive: true)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)

            if coach.messages.isEmpty && !coach.isSending {
                Spacer()
                Text("Ask about the plan,\nor change a session.")
                    .font(AppFont.semibold(24))
                    .foregroundStyle(ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        VStack(alignment: .leading, spacing: 16) {
                            ForEach(coach.messages) { message in
                                if message.isUser {
                                    HStack {
                                        Spacer(minLength: 48)
                                        Text(message.text)
                                            .font(AppFont.medium(15))
                                            .foregroundStyle(Color(white: 0.28))
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 11)
                                            .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    }
                                } else {
                                    VStack(alignment: .leading, spacing: 10) {
                                        MarkdownText(text: message.text)
                                        ForEach(Array(message.widgets.enumerated()), id: \.offset) { _, widget in
                                            ChatWidgetView(widget: widget, coach: coach)
                                        }
                                    }
                                }
                            }
                            if coach.isSending {
                                liveCard
                            }
                            if generator.isGenerating {
                                generationRow
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .id("bottom")
                    }
                    .onTapGesture { focused = false }
                    .onChange(of: coach.messages.count) { _, _ in
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("bottom", anchor: .bottom)
                        }
                    }
                    .onChange(of: coach.liveTick) { _, _ in
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                    .onAppear {
                        proxy.scrollTo("bottom", anchor: .bottom)
                    }
                }
            }

            if coach.messages.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions, id: \.self) { prompt in
                            Button {
                                Task { await send(prompt) }
                            } label: {
                                Text(prompt)
                                    .font(AppFont.medium(12))
                                    .foregroundStyle(Color(white: 0.35))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .liquidGlass(in: Capsule(), interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 10)
            }

            if let error = coach.errorMessage, coach.messages.last?.text != error {
                Text(error)
                    .font(AppFont.regular(13))
                    .foregroundStyle(Color(red: 0.62, green: 0.22, blue: 0.22))
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)
            }

            composer
                .padding(.horizontal, 16)
                .padding(.bottom, 12)
        }
        .background(chatBackground)
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            coach.attach(chatStore)
        }
        .onChange(of: coach.wantsCalendar) { _, wants in
            if wants, !coach.isSending {
                coach.wantsCalendar = false
                onOpenCalendar()
            }
        }
        .onChange(of: coach.isSending) { _, sending in
            if !sending, coach.wantsCalendar {
                coach.wantsCalendar = false
                onOpenCalendar()
            }
        }
    }

    private var composer: some View {
        HStack(spacing: 10) {
            TextField("Talk about your plan...", text: $draft, axis: .vertical)
                .font(AppFont.medium(16))
                .focused($focused)
                .lineLimit(1...3)
                .submitLabel(.send)
                .onSubmit(submitFromKeyboard)
                .onChange(of: draft) { _, value in
                    if value.contains("\n") {
                        draft = value.replacingOccurrences(of: "\n", with: "")
                        submitFromKeyboard()
                    }
                }

            Button {
                Task { await send(draft) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(AppFont.bold(14))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
                    .liquidGlass(in: Circle(), tint: ink, interactive: true)
            }
            .buttonStyle(.plain)
            .disabled(coach.isSending)
            .opacity(coach.isSending ? 0.5 : 1)
        }
        .padding(.leading, 18)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .liquidGlass(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 18, y: 8)
    }

    private var liveCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(Color(red: 0.18, green: 0.48, blue: 0.78))
                    Text(coach.liveStatus.isEmpty ? "Thinking" : coach.liveStatus)
                        .font(AppFont.medium(13))
                        .foregroundStyle(Color(red: 0.18, green: 0.48, blue: 0.78))
                }
                if !coach.liveThinking.isEmpty {
                    Text(coach.liveThinking)
                        .font(AppFont.regular(12))
                        .foregroundStyle(Color(white: 0.45))
                        .lineLimit(5)
                        .truncationMode(.head)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlass(in: RoundedRectangle(cornerRadius: 16, style: .continuous))

            if !coach.liveText.isEmpty {
                MarkdownText(text: coach.liveText)
            }
        }
    }

    private var generationRow: some View {
        HStack(spacing: 8) {
            ProgressView()
                .controlSize(.mini)
            Text(generator.progressText.isEmpty ? "Generating your plan" : generator.progressText)
                .font(AppFont.medium(13))
                .foregroundStyle(Color(white: 0.35))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .liquidGlass(in: Capsule())
    }

    private var chatBackground: some View {
        LinearGradient(
            colors: [
                Color(red: 0.62, green: 0.84, blue: 0.96),
                Color(red: 0.93, green: 0.96, blue: 0.98),
                Color.white,
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

}

private struct ChatSidePanel: View {
    @Environment(ChatStore.self) private var chatStore
    var coach: PlanCoach
    var onNewChat: () -> Void
    var onOpen: (UUID) -> Void
    var onCalendar: () -> Void
    var onSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Track")
                .font(AppFont.semibold(18))
                .foregroundStyle(Color(white: 0.18))
                .padding(.horizontal, 24)
                .padding(.top, 28)
                .padding(.bottom, 26)

            panelRow(icon: "square.and.pencil", title: "New Chat", emphasized: true, action: onNewChat)

            Rectangle()
                .fill(Color(white: 0.91))
                .frame(height: 1)
                .padding(.horizontal, 20)
                .padding(.top, 20)
                .padding(.bottom, 16)

            Text("Recents")
                .font(AppFont.medium(16))
                .foregroundStyle(Color(white: 0.29))
                .padding(.horizontal, 24)
                .padding(.bottom, 14)

            if chatStore.sessions.isEmpty {
                Text("No recent chats")
                    .font(AppFont.regular(14))
                    .foregroundStyle(Color(white: 0.56))
                    .padding(.horizontal, 24)
                Spacer()
            } else {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(chatStore.sessions.sorted { $0.updatedAt > $1.updatedAt }) { session in
                            Button {
                                onOpen(session.id)
                            } label: {
                                Text(session.title)
                                    .font(chatStore.activeID == session.id ? AppFont.semibold(14) : AppFont.medium(14))
                                    .foregroundStyle(Color(white: 0.37))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete", role: .destructive) {
                                    chatStore.delete(session.id)
                                    coach.loadActive()
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 24)
                }
            }

            HStack(spacing: 12) {
                Circle()
                    .fill(Color(white: 0.29))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Text("T")
                            .font(AppFont.medium(12))
                            .foregroundStyle(.white)
                    }
                Text("Athlete")
                    .font(AppFont.medium(14))
                    .foregroundStyle(Color(white: 0.29))
                Spacer()
                Button(action: onSettings) {
                    Image(systemName: "gearshape")
                        .font(AppFont.medium(18))
                        .foregroundStyle(Color(white: 0.29))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .frame(height: 72)
        }
        .frame(width: 334)
        .frame(maxHeight: .infinity)
        .liquidGlass(
            in: UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 28,
                topTrailingRadius: 28,
                style: .continuous
            ),
            tint: .white.opacity(0.55)
        )
        .ignoresSafeArea(edges: .vertical)
    }

    private func panelRow(icon: String, title: String, emphasized: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(AppFont.medium(18))
                    .frame(width: 24, height: 24)
                Text(title)
                    .font(AppFont.medium(16))
                Spacer()
            }
            .foregroundStyle(emphasized ? Color(red: 0.18, green: 0.52, blue: 0.96) : Color(white: 0.29))
            .padding(.horizontal, 24)
        }
        .buttonStyle(.plain)
    }
}

extension PlanChatView {
    private func submitFromKeyboard() {
        if draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || coach.isSending {
            focused = false
        } else {
            Task { await send(draft) }
        }
    }

    private func send(_ text: String) async {
        let outgoing = text
        draft = ""
        focused = false
        await coach.send(
            outgoing,
            settings: settings,
            planStore: planStore,
            taskStore: taskStore,
            athlete: athlete,
            generator: generator,
            activity: activity,
            health: health
        )
    }
}
