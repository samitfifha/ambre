import Foundation

public enum SessionStatus: String, Codable, Sendable { case waiting, error, working, done }

public struct PendingItem: Codable, Hashable, Sendable {
    public var agent: String
    public var key: String
    public var detail: String

    public init(agent: String, key: String, detail: String) {
        self.agent = agent; self.key = key; self.detail = detail
    }
}

/// Mêmes clés JSON que le prototype Python.
public struct Session: Codable, Equatable, Sendable {
    public var id: String
    public var cwd: String
    public var status: SessionStatus
    public var detail: String
    public var pending: [PendingItem]
    public var lastPrompt: String
    public var ended: Bool
    public var updatedAt: Double
    public var pid: Int32?
    public var started: String?
    public var tty: String?
    public var bundleId: String?
    public var branch: String?
    public var changedFiles: Int?
    public var tool: Tool?

    enum CodingKeys: String, CodingKey {
        case id, cwd, status, detail, pending, ended, pid, started, tty, branch, tool
        case lastPrompt = "last_prompt"
        case updatedAt = "updated_at"
        case bundleId = "bundle_id"
        case changedFiles = "changed_files"
    }

    public static func new(id: String, cwd: String) -> Session {
        Session(id: id, cwd: cwd, status: .done, detail: "prête", pending: [],
                lastPrompt: "", ended: false, updatedAt: 0)
    }
}

/// Décodage tolérant : un champ de mauvais type vaut nil.
public struct HookEvent: Decodable, Sendable {
    public var name, sessionId, cwd, prompt, source, toolName, agentId, error, notificationType: String?
    public var toolInput: JSONValue?

    enum CodingKeys: String, CodingKey {
        case name = "hook_event_name", sessionId = "session_id", cwd, prompt, source
        case toolName = "tool_name", toolInput = "tool_input", agentId = "agent_id"
        case error, notificationType = "notification_type"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? { (try? c.decodeIfPresent(String.self, forKey: key)) ?? nil }
        name = text(.name); sessionId = text(.sessionId); cwd = text(.cwd)
        prompt = text(.prompt); source = text(.source); toolName = text(.toolName)
        agentId = text(.agentId); error = text(.error); notificationType = text(.notificationType)
        toolInput = (try? c.decodeIfPresent(JSONValue.self, forKey: .toolInput)) ?? nil
    }
}
