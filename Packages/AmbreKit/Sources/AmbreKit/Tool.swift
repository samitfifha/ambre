import Foundation

/// L'assistant de code qui envoie les événements. Absent d'une session = Claude.
public enum Tool: String, Codable, CaseIterable, Sendable {
    case claude, codex, gemini

    /// `nil` ou inconnu : Claude, comme avant l'option.
    public init(argument: String?) { self = argument.flatMap(Tool.init(rawValue:)) ?? .claude }

    public var displayName: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .gemini: "Gemini"
        }
    }

    /// Le fichier de réglages qui reçoit les hooks.
    public func settingsURL(home: URL) -> URL {
        switch self {
        case .claude: home.appendingPathComponent(".claude/settings.json")
        case .codex: home.appendingPathComponent(".codex/hooks.json")
        case .gemini: home.appendingPathComponent(".gemini/settings.json")
        }
    }

    /// L'outil est installé si son dossier existe ; sinon on ne crée rien chez lui.
    public func folderExists(home: URL) -> Bool {
        var isFolder: ObjCBool = false
        let path = settingsURL(home: home).deletingLastPathComponent().path
        return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    static let geminiNames = ["BeforeAgent": "UserPromptSubmit", "AfterAgent": "Stop",
                              "BeforeTool": "PreToolUse", "AfterTool": "PostToolUse"]

    /// Ramène l'événement aux noms de Claude Code ; Codex les utilise déjà.
    func translate(_ event: HookEvent) -> HookEvent {
        guard self == .gemini else { return event }
        var e = event
        e.name = e.name.map { Self.geminiNames[$0] ?? $0 }
        if e.name == "Notification" && e.notificationType == "ToolPermission" { e.notificationType = "permission_prompt" }
        return e
    }
}
