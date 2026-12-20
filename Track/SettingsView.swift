import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AISettingsStore.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var draftKeys: [AIProvider: String] = [:]
    @State private var model = ""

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
                                .background(.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                            .background(.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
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
                            .background(.white.opacity(0.86), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                .padding(20)
            }
            .background(settingsBackground)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        save()
                        dismiss()
                    }
                    .font(AppFont.semibold(16))
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                }
            }
            .onAppear {
                model = settings.model
                for provider in AIProvider.allCases {
                    draftKeys[provider] = settings.key(for: provider)
                }
            }
        }
    }

    private var keyBinding: Binding<String> {
        Binding(
            get: { draftKeys[settings.provider] ?? "" },
            set: { draftKeys[settings.provider] = $0 }
        )
    }

    private var settingsBackground: some View {
        LinearGradient(
            colors: [
                Color(red: 0.55, green: 0.80, blue: 0.96),
                Color(red: 0.86, green: 0.93, blue: 0.98),
                Color(red: 0.96, green: 0.97, blue: 0.98),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }

    private func save() {
        for provider in AIProvider.allCases {
            settings.setKey(draftKeys[provider] ?? "", for: provider)
        }
        let trimmed = model.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.model = trimmed.isEmpty ? settings.provider.defaultModel : trimmed
    }
}
