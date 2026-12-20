import Foundation
import SwiftUI

enum AIProvider: String, Codable, CaseIterable, Identifiable {
    case openai
    case openrouter
    case anthropic
    case xai

    var id: String { rawValue }

    var title: String {
        switch self {
        case .openai: "OpenAI"
        case .openrouter: "OpenRouter"
        case .anthropic: "Anthropic"
        case .xai: "xAI"
        }
    }

    var defaultModel: String {
        switch self {
        case .openai: "gpt-4o-mini"
        case .openrouter: "openai/gpt-4o-mini"
        case .anthropic: "claude-sonnet-4-5"
        case .xai: "grok-3-mini"
        }
    }

    var keyAccount: String { "api-key-\(rawValue)" }
}

@Observable
final class AISettingsStore {
    var provider: AIProvider {
        didSet { UserDefaults.standard.set(provider.rawValue, forKey: "ai.provider") }
    }

    var model: String {
        didSet { UserDefaults.standard.set(model, forKey: "ai.model.\(provider.rawValue)") }
    }

    init() {
        let stored = UserDefaults.standard.string(forKey: "ai.provider") ?? AIProvider.openai.rawValue
        let provider = AIProvider(rawValue: stored) ?? .openai
        self.provider = provider
        self.model = UserDefaults.standard.string(forKey: "ai.model.\(provider.rawValue)") ?? provider.defaultModel
    }

    var apiKey: String {
        get { KeychainStore.get(account: provider.keyAccount) }
        set { KeychainStore.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), account: provider.keyAccount) }
    }

    var hasKey: Bool { !apiKey.isEmpty }

    func select(_ provider: AIProvider) {
        self.provider = provider
        model = UserDefaults.standard.string(forKey: "ai.model.\(provider.rawValue)") ?? provider.defaultModel
    }

    func key(for provider: AIProvider) -> String {
        KeychainStore.get(account: provider.keyAccount)
    }

    func setKey(_ key: String, for provider: AIProvider) {
        KeychainStore.set(key.trimmingCharacters(in: .whitespacesAndNewlines), account: provider.keyAccount)
    }
}
