import SwiftUI

struct PlanChatView: View {
    @Environment(AISettingsStore.self) private var settings
    @Environment(PlanStore.self) private var planStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(AthleteStore.self) private var athlete
    @Environment(ChatStore.self) private var chatStore

    @Bindable var coach: PlanCoach
    var generator: PlanGenerator
    var onClose: () -> Void
    var onOpenCalendar: () -> Void
    var initialPrompt: String = ""

    @State private var draft = ""
    @State private var showingHistory = false
    @State private var showingSettings = false
    @FocusState private var focused: Bool

    private let ink = Color(red: 0.08, green: 0.16, blue: 0.24)

    private let suggestions = [
        "What is today's session?",
        "Make tomorrow a rest day",
        "Move Saturday's long run",
        "Open the calendar",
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
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.7), in: Circle())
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
                        .frame(width: 36, height: 36)
                        .background(.white.opacity(0.7), in: Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 8)

            if coach.messages.isEmpty {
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
                                            .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                            .overlay {
                                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                    .stroke(Color(white: 0.91), lineWidth: 1)
                                            }
                                    }
                                } else {
                                    Text(message.text)
                                        .font(AppFont.regular(15))
                                        .foregroundStyle(Color(white: 0.28))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            if coach.isSending {
                                Text("Thinking")
                                    .font(AppFont.medium(14))
                                    .foregroundStyle(Color(red: 0.18, green: 0.48, blue: 0.78))
                            }
                        }
                        .padding(.horizontal, 22)
                        .padding(.vertical, 12)
                        .id("bottom")
                    }
                    .onTapGesture { focused = false }
                    .onChange(of: coach.messages.count) { _, _ in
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
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(.white.opacity(0.8), in: Capsule())
                                    .overlay { Capsule().stroke(Color(white: 0.90), lineWidth: 1) }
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
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { focused = false }
            }
        }
        .onAppear {
            coach.attach(chatStore)
            applyComposerSeed()
            focused = false
        }
        .onChange(of: coach.composerSeed) { _, seed in
            if !seed.isEmpty { applyComposerSeed() }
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
                .onSubmit { Task { await send(draft) } }

            if focused {
                Button {
                    focused = false
                } label: {
                    Image(systemName: "keyboard.chevron.compact.down")
                        .font(AppFont.medium(16))
                        .foregroundStyle(ink.opacity(0.7))
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
            }

            Button {
                Task { await send(draft) }
            } label: {
                Image(systemName: "arrow.up")
                    .font(AppFont.bold(14))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(ink, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(coach.isSending)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.white, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: .black.opacity(0.06), radius: 18, y: 8)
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
        .background(Color(white: 0.98))
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 20,
                topTrailingRadius: 20,
                style: .continuous
            )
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
    private func applyComposerSeed() {
        if !coach.composerSeed.isEmpty {
            draft = coach.composerSeed
            coach.composerSeed = ""
        } else if draft.isEmpty, !initialPrompt.isEmpty {
            draft = initialPrompt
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
            generator: generator
        )
    }
}
