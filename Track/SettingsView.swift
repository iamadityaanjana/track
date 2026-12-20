import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AISettingsStore.self) private var settings
    @Environment(AthleteStore.self) private var athlete
    @Environment(PlanStore.self) private var planStore
    @Environment(TaskStore.self) private var taskStore
    @Environment(PlanGenerator.self) private var generator
    @State private var draftKeys: [AIProvider: String] = [:]
    @State private var model = ""
    @State private var confirmRegenerate = false

    private let ink = Color(red: 0.10, green: 0.22, blue: 0.32)

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Use your own key. Track does not ship a shared model account.")
                        .font(AppFont.regular(15))
                        .foregroundStyle(ink.opacity(0.62))

                    VStack(spacing: 10) {
                        ForEach(AIProvider.allCases) { provider in
                            Button {
                                settings.select(provider)
                                model = settings.model
                            } label: {
                                HStack {
                                    Text(provider.title)
                                        .font(AppFont.medium(16))
                                        .foregroundStyle(ink)
                                    Spacer()
                                    if settings.provider == provider {
                                        Image(systemName: "checkmark")
                                            .font(AppFont.semibold(14))
                                            .foregroundStyle(Color(red: 0.18, green: 0.52, blue: 0.96))
                                    }
                                }
                                .padding(.horizontal, 16)
                                .frame(height: 52)
                                .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("API key")
                            .font(AppFont.medium(14))
                            .foregroundStyle(ink.opacity(0.55))
                        SecureField("Paste \(settings.provider.title) key", text: keyBinding)
                            .font(AppFont.regular(16))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                            .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Model")
                            .font(AppFont.medium(14))
                            .foregroundStyle(ink.opacity(0.55))
                        TextField(settings.provider.defaultModel, text: $model)
                            .font(AppFont.regular(16))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                            .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    planSection
                }
                .padding(20)
                .padding(.bottom, menuBarClearance)
            }
            .background(settingsBackground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") { save() }
                        .font(AppFont.semibold(16))
                }
            }
            .onDisappear { save() }
            .onAppear {
                model = settings.model
                for provider in AIProvider.allCases {
                    draftKeys[provider] = settings.key(for: provider)
                }
            }
            .alert("Regenerate training plan?", isPresented: $confirmRegenerate) {
                Button("Cancel", role: .cancel) {}
                Button("Regenerate", role: .destructive) { startPlan() }
            } message: {
                Text("This replaces the current plan. You can still ask Coach to adjust days after it finishes.")
            }
        }
    }

    private var planSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Training plan")
                .font(AppFont.medium(14))
                .foregroundStyle(ink.opacity(0.55))

            if generator.isGenerating {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(ink)
                    Text(generator.progressText.isEmpty ? "Generating your plan" : generator.progressText)
                        .font(AppFont.medium(15))
                        .foregroundStyle(ink.opacity(0.75))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Button {
                    if planStore.plan == nil {
                        startPlan()
                    } else {
                        confirmRegenerate = true
                    }
                } label: {
                    Text(planStore.plan == nil ? "Generate training plan" : "Regenerate training plan")
                        .font(AppFont.semibold(16))
                        .foregroundStyle(ink)
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
                        .liquidGlass(in: RoundedRectangle(cornerRadius: 18, style: .continuous), interactive: true)
                }
                .buttonStyle(.plain)
            }

            if let error = generator.errorMessage {
                Text(error)
                    .font(AppFont.regular(13))
                    .foregroundStyle(Color(red: 0.62, green: 0.22, blue: 0.22))
            }
        }
    }

    private func startPlan() {
        save()
        guard settings.hasKey else {
            generator.errorMessage = "Add an API key first."
            return
        }
        generator.start(profile: athlete.profile, settings: settings, planStore: planStore, taskStore: taskStore)
    }

    private var keyBinding: Binding<String> {
        Binding(
            get: { draftKeys[settings.provider] ?? "" },
            set: { draftKeys[settings.provider] = $0 }
        )
    }

    private var settingsBackground: some View {
        TrackBackground()
    }

    private func save() {
        for provider in AIProvider.allCases {
            settings.setKey(draftKeys[provider] ?? "", for: provider)
        }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.model = trimmed.isEmpty ? settings.provider.defaultModel : trimmed
    }
}
