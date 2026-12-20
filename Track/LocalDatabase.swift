import Foundation

enum LocalDatabase {
    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static func url(_ name: String) -> URL {
        folder.appendingPathComponent(name)
    }

    static func save<T: Encodable>(_ value: T, as name: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    static func load<T: Decodable>(_ type: T.Type, from name: String) -> T? {
        guard let data = try? Data(contentsOf: url(name)) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}

struct ChatSession: Codable, Identifiable, Equatable {
    var id: UUID
    var title: String
    var updatedAt: Date
    var messages: [StoredChatMessage]
}

struct StoredChatMessage: Codable, Equatable, Identifiable {
    var id: UUID
    var isUser: Bool
    var text: String
    var widgets: [ChatWidget]?
}

struct AIUsageRecord: Codable, Equatable {
    var date: Date
    var provider: String
    var model: String
    var purpose: String
    var promptChars: Int
    var replyChars: Int
}

@Observable
final class ChatStore {
    private(set) var sessions: [ChatSession] = []
    var activeID: UUID?
    /// A chat that has been started but has no messages yet. It only enters history once something is sent.
    private var pending: ChatSession?

    init() {
        sessions = (LocalDatabase.load([ChatSession].self, from: "chat-history.json") ?? []).filter { !$0.messages.isEmpty }
        activeID = sessions.sorted { $0.updatedAt > $1.updatedAt }.first?.id
        persist()
    }

    var active: ChatSession? {
        if let pending, pending.id == activeID { return pending }
        return sessions.first { $0.id == activeID }
    }

    func startNew() -> ChatSession {
        let session = ChatSession(id: UUID(), title: "New chat", updatedAt: Date(), messages: [])
        pending = session
        activeID = session.id
        return session
    }

    func open(_ id: UUID) {
        activeID = id
    }

    func save(messages: [CoachMessage], titleHint: String?) {
        if activeID == nil || active == nil {
            _ = startNew()
        }
        guard !messages.isEmpty else { return }
        if let pending, pending.id == activeID {
            sessions.insert(pending, at: 0)
            self.pending = nil
        }
        guard let id = activeID, let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        sessions[index].messages = messages.map { StoredChatMessage(id: $0.id, isUser: $0.isUser, text: $0.text, widgets: $0.widgets.isEmpty ? nil : $0.widgets) }
        sessions[index].updatedAt = Date()
        if let titleHint, sessions[index].title == "New chat" {
            sessions[index].title = String(titleHint.prefix(42))
        }
        persist()
    }

    func delete(_ id: UUID) {
        if pending?.id == id { pending = nil }
        sessions.removeAll { $0.id == id }
        if activeID == id {
            activeID = sessions.first?.id
        }
        persist()
    }

    private func persist() {
        LocalDatabase.save(sessions, as: "chat-history.json")
    }
}

enum AIUsageLog {
    static func record(provider: String, model: String, purpose: String, promptChars: Int, replyChars: Int) {
        var rows = LocalDatabase.load([AIUsageRecord].self, from: "ai-usage.json") ?? []
        rows.append(
            AIUsageRecord(
                date: Date(),
                provider: provider,
                model: model,
                purpose: purpose,
                promptChars: promptChars,
                replyChars: replyChars
            )
        )
        if rows.count > 200 { rows.removeFirst(rows.count - 200) }
        LocalDatabase.save(rows, as: "ai-usage.json")
    }
}
