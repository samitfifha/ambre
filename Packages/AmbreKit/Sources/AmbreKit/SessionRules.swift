import CryptoKit
import Foundation

/// Règles métier pures : comment un événement change l'état d'une session.
public enum SessionRules {
    public static let maxPromptLength = 200
    public static let maxDetailLength = 70

    // Ces outils s'arrêtent toujours pour attendre l'utilisateur.
    static let questionTools = [
        "AskUserQuestion": "te pose une question",
        "ExitPlanMode": "attend ton avis sur son plan",
    ]
    static let waitingNotifications = [
        "permission_prompt": "attend ton accord",
        "elicitation_dialog": "attend une information",
        "elicitation_url_dialog": "te demande d'ouvrir un lien",
    ]
    static let errorLabels = [
        "rate_limit": "limite d'utilisation atteinte",
        "authentication_failed": "connexion à refaire",
        "billing_error": "problème de facturation",
        "server_error": "erreur du serveur",
        "max_output_tokens": "réponse trop longue",
    ]
    static let notificationKey = "notification"

    public static func apply(_ event: HookEvent, to session: Session, now: Double) -> Session {
        var s = session
        s.updatedAt = now
        let agent = event.agentId ?? ""
        switch event.name ?? "" {
        case "SessionStart":
            if event.source != "compact" { // survient au milieu d'une réponse
                s.status = .done; s.detail = "prête"; s.pending = []; s.ended = false
            }
        case "UserPromptSubmit":
            let prompt = (event.prompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !prompt.isEmpty && !prompt.hasPrefix("<") { // « < » : message interne
                s.lastPrompt = shorten(prompt, limit: maxPromptLength)
            }
            clear(&s, agent: "")
            s.status = .working; s.detail = "réfléchit"; s.ended = false
        case "PreToolUse":
            let name = event.toolName ?? ""
            if let label = questionTools[name] { addPending(&s, event, label) }
            if agent.isEmpty {
                s.status = .working; s.detail = describeTool(name, event.toolInput); s.ended = false
            }
        case "PermissionRequest":
            let name = event.toolName ?? ""
            let action = describeTool(name, event.toolInput)
            addPending(&s, event, questionTools[name] ?? "attend ton accord (\(action))")
        case "PostToolUse", "PostToolUseFailure":
            // Ne relance jamais « travaille » : ce hook asynchrone peut arriver après la fin.
            let key = toolKey(event)
            s.pending.removeAll { $0.agent == agent && ($0.key == key || $0.key == notificationKey) }
        case "PostToolBatch", "SubagentStop":
            clear(&s, agent: agent)
        case "Stop":
            clear(&s, agent: ""); s.status = .done; s.detail = "a fini"
        case "StopFailure":
            clear(&s, agent: "")
            s.status = .error; s.detail = errorLabels[event.error ?? ""] ?? "erreur"
        case "Interrupt":
            interrupt(&s)
        case "Notification":
            let kind = event.notificationType ?? ""
            if kind == "idle_prompt" && s.status == .working {
                interrupt(&s) // filet de sécurité si « Interrupt » n'existe pas
            } else if let label = waitingNotifications[kind], s.pending.isEmpty {
                s.pending.append(PendingItem(agent: "", key: notificationKey, detail: label))
            }
        case "SessionEnd":
            s.status = .done; s.detail = "fermée"; s.pending = []; s.ended = true
        default: break
        }
        return s
    }

    public static func displayState(_ s: Session) -> SessionStatus {
        if s.ended { return .done }
        return s.pending.isEmpty ? s.status : .waiting
    }

    public static func displayDetail(_ s: Session) -> String {
        if let first = s.pending.first, !s.ended { return first.detail }
        return s.detail
    }

    /// Décrit un outil sans recopier une commande, qui peut contenir un secret.
    public static func describeTool(_ name: String, _ input: JSONValue?) -> String {
        func field(_ k: String) -> String? { input?[k]?.string.flatMap { $0.isEmpty ? nil : $0 } }
        let path = field("file_path") ?? field("notebook_path")
        let file = path.flatMap { $0.split(separator: "/").last.map(String.init) } ?? "un fichier"
        switch name {
        case "Edit", "MultiEdit", "Write", "NotebookEdit": return "modifie \(file)"
        case "Read": return "lit \(file)"
        case "Grep", "Glob": return "cherche dans le code"
        case "WebFetch", "WebSearch": return "cherche sur le web"
        case "Bash": return shorten(field("description") ?? "lance une commande", limit: maxDetailLength)
        case "Task", "Agent":
            return shorten("délègue : \(field("description") ?? "une tâche")", limit: maxDetailLength)
        default:
            if name.hasPrefix("mcp__") { return "utilise \(name.components(separatedBy: "__")[1])" }
            return "utilise \(name.isEmpty ? "un outil" : name)"
        }
    }

    public static func shorten(_ text: String, limit: Int) -> String {
        let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if flat.count <= limit { return flat }
        var cut = String(flat.prefix(limit - 1))
        while cut.last?.isWhitespace == true { cut.removeLast() }
        return cut + "…"
    }

    public static func projectName(_ cwd: String?) -> String {
        let name = (cwd ?? "").split(separator: "/").last.map(String.init) ?? ""
        return name.isEmpty ? "Sans projet" : name
    }

    // MARK: - Aides

    static func interrupt(_ s: inout Session) { s.status = .done; s.detail = "interrompue"; s.pending = [] }

    static func clear(_ s: inout Session, agent: String) { s.pending.removeAll { $0.agent == agent } }

    static func addPending(_ s: inout Session, _ event: HookEvent, _ detail: String) {
        let agent = event.agentId ?? "", key = toolKey(event)
        if s.pending.contains(where: { $0.agent == agent && $0.key == key }) { return }
        s.pending.append(PendingItem(agent: agent, key: key, detail: detail))
    }

    // Cette clé diffère du hash Python du prototype : une permission en attente pendant la migration reste orange
    // jusqu'au prochain Stop/PostToolBatch (elle se corrige seule).
    static func toolKey(_ event: HookEvent) -> String {
        let input: JSONValue = event.toolInput.flatMap { if case .object = $0 { $0 } else { nil } } ?? .object([:])
        let name: JSONValue = event.toolName.map(JSONValue.string) ?? .null
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = (try? encoder.encode(JSONValue.array([name, input]))) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined().prefix(16).description
    }
}
