import Foundation

public enum ClaudeSettingsError: Error, Equatable, LocalizedError, CustomStringConvertible {
    case invalidJSON(String), unexpectedFormat(String), hooksFormat, eventFormat(String)

    public var description: String {
        switch self {
        case .invalidJSON(let path): "\(path) n'est pas un JSON valide ; rien n'a été modifié."
        case .unexpectedFormat(let path): "\(path) a un format inattendu ; rien n'a été modifié."
        case .hooksFormat: "La partie « hooks » des réglages a un format inattendu."
        case .eventFormat(let event): "Le hook « \(event) » a un format inattendu."
        }
    }

    public var errorDescription: String? { description }
}

/// Branche et débranche Ambre dans les réglages de Claude Code. Portage de `engine/settings.py`.
public struct ClaudeSettings: Sendable {
    static let interruptVersion = [2, 1, 335]
    static let asyncEvents: [(String, String?)] = [
        ("SessionStart", nil), ("UserPromptSubmit", nil), ("PreToolUse", nil), ("PermissionRequest", nil),
        ("PostToolUse", nil), ("PostToolUseFailure", nil), ("PostToolBatch", nil), ("SubagentStop", nil),
        ("Stop", nil), ("StopFailure", nil),
        ("Notification", "permission_prompt|elicitation_dialog|elicitation_url_dialog|idle_prompt"),
    ]
    // Le prototype écrivait `/usr/bin/python3 -I <…>/.claude-feu/engine`, avec ou sans guillemets.
    static let codexAsyncEvents = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse", "Stop"]
    static let geminiEvents = ["SessionStart", "BeforeAgent", "BeforeTool", "AfterTool", "AfterAgent", "Notification", "SessionEnd"]
    static let markers = appMarkers + ["/.claude-feu/engine"]
    // L'app s'appelait Claude Feu : ses hooks sont remplacés comme les nôtres.
    static let appMarkers = ["ambre-hook'", "ambre-hook ", "claude-feu-hook'", "claude-feu-hook "]

    let url: URL
    let store: Store
    let tool: Tool
    /// Un lien symbolique reste un lien : c'est sa cible qui est écrite. Résolu à chaque usage.
    public var settingsURL: URL { Self.followLinks(url) }

    public static var defaultURL: URL {
        followLinks(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/settings.json"))
    }

    /// Suit les liens à la main : `resolvingSymlinksInPath` laisse tel quel un lien vers une cible absente.
    static func followLinks(_ start: URL) -> URL {
        var url = start
        for _ in 0..<32 {
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { break }
            url = target.hasPrefix("/") ? URL(fileURLWithPath: target)
                : url.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL
        }
        return url
    }

    public init(settingsURL: URL = ClaudeSettings.defaultURL, store: Store, tool: Tool = .claude) {
        url = settingsURL
        self.store = store
        self.tool = tool
    }

    /// Ajoute les hooks et la barre d'état. Retourne la sauvegarde, s'il y en a une.
    public func install(hook: URL, claudeVersion: [Int]?) throws -> URL? {
        let before = try load()
        var settings = before
        try removeHooks(&settings)
        var hooks = settings["hooks"] as? [String: Any] ?? [:]
        func add(_ event: String, _ matcher: String?, _ options: [String: Any]) {
            hooks[event] = (hooks[event] as? [Any] ?? []) + [Self.entry(hook, tool, matcher, options)]
        }
        switch tool {
        case .claude:
            for (event, matcher) in Self.asyncEvents { add(event, matcher, ["async": true]) }
            add("SessionEnd", nil, ["timeout": 5])
            if let claudeVersion, !claudeVersion.lexicographicallyPrecedes(Self.interruptVersion) {
                add("Interrupt", nil, ["timeout": 5])
            }
        case .codex:
            for event in Self.codexAsyncEvents { add(event, nil, ["async": true]) }
            for event in ["SessionEnd", "Interrupt"] { add(event, nil, ["timeout": 5]) }
        case .gemini:
            for event in Self.geminiEvents { add(event, nil, ["timeout": 5000]) }  // millisecondes
        }
        settings["hooks"] = hooks
        guard tool == .claude else { return try save(settings, before: before) }  // barre d'état : Claude seulement
        let current = settings["statusLine"]
        if !Self.isOurs(current) {
            let config = try JSONSerialization.data(withJSONObject: ["original_status_line": current ?? NSNull()],
                                                    options: Self.writing)
            try Store.write(config + Data("\n".utf8), to: store.configURL)
        }
        var line = current as? [String: Any] ?? [:]
        line["type"] = "command"
        line["command"] = "\(TerminalCommand.shellQuote(hook.path)) statusline"
        settings["statusLine"] = line
        return try save(settings, before: before)
    }

    public func uninstall() throws -> URL? {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return nil }
        let before = try load()
        var settings = before
        try removeHooks(&settings)
        if tool == .claude && Self.isOurs(settings["statusLine"]) {
            let original = (try? Data(contentsOf: store.configURL))
                .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["original_status_line"]
            if Self.isTruthy(original) {
                settings["statusLine"] = original
            } else {
                settings["statusLine"] = nil
            }
        }
        return try save(settings, before: before)
    }

    /// Vrai s'il y a au moins une entrée Ambre et qu'elles pointent toutes vers `hook`.
    public func isInstalled(hook: URL) -> Bool {
        guard let settings = try? load() else { return false }
        let ours = Self.ourEntries(settings)
        let prefix = TerminalCommand.shellQuote(hook.path) + " "
        return !ours.isEmpty && ours.allSatisfy { Self.command($0).hasPrefix(prefix) }
    }

    /// Vrai si un hook ou la barre d'état vient de l'app (pas du prototype), où qu'elle soit.
    public func hasAppHooks() -> Bool {
        guard let settings = try? load() else { return false }
        return Self.ourEntries(settings).contains { Self.isOurs($0, markers: Self.appMarkers) }
    }

    public func originalStatusLine() -> JSONValue? {
        let config = (try? Data(contentsOf: store.configURL)).flatMap { try? JSONDecoder().decode(JSONValue.self, from: $0) }
        let line = config?["original_status_line"]
        return line == .null ? nil : line
    }

    public static var claudeCandidates: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        return (["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"] + path.split(separator: ":").map(String.init))
            .map { URL(fileURLWithPath: $0).appendingPathComponent("claude") }
    }

    /// L'app lancée depuis le Finder n'a pas le PATH du terminal, d'où les emplacements fixes.
    public static func claudeVersion(candidates: [URL] = ClaudeSettings.claudeCandidates) -> [Int]? {
        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate.path) {
            if let output = runProcess(candidate, ["--version"], timeout: 15)?.output,
               let match = output.firstMatch(of: /(\d+)\.(\d+)\.(\d+)/) {
                return [match.1, match.2, match.3].compactMap { Int($0) }
            }
        }
        return nil
    }

    // MARK: - Détails

    private static let writing: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]

    private static func command(_ entry: Any?) -> String {
        (entry as? [String: Any])?["command"] as? String ?? ""
    }

    private static func isOurs(_ entry: Any?, markers: [String] = markers) -> Bool {
        entry is [String: Any] && markers.contains { command(entry).contains($0) }
    }

    /// Nos entrées de hooks et notre barre d'état, prototype compris.
    private static func ourEntries(_ settings: [String: Any]) -> [Any] {
        var ours: [Any] = []
        for case let groups as [Any] in (settings["hooks"] as? [String: Any] ?? [:]).values {
            for case let group as [String: Any] in groups {
                ours += (group["hooks"] as? [Any] ?? []).filter { isOurs($0) }
            }
        }
        if isOurs(settings["statusLine"]) { ours.append(settings["statusLine"]!) }
        return ours
    }

    private static func entry(_ hook: URL, _ tool: Tool, _ matcher: String?, _ options: [String: Any]) -> [String: Any] {
        // « || true » : un code de sortie 2 pourrait bloquer Claude Code.
        let option = tool == .claude ? "" : " --outil \(tool.rawValue)"
        let command = "\(TerminalCommand.shellQuote(hook.path)) hook\(option) >/dev/null 2>&1 || true"
        var entry: [String: Any] = ["hooks": [["type": "command", "command": command].merging(options) { $1 }]]
        if let matcher { entry["matcher"] = matcher }
        return entry
    }

    private func removeHooks(_ settings: inout [String: Any]) throws {
        guard settings["hooks"] != nil else { return }
        guard var hooks = settings["hooks"] as? [String: Any] else { throw ClaudeSettingsError.hooksFormat }
        for (event, value) in hooks {
            guard let groups = value as? [Any] else { throw ClaudeSettingsError.eventFormat(event) }
            let kept = groups.compactMap(Self.withoutOurs)
            hooks[event] = kept.isEmpty && !groups.isEmpty ? nil : kept
        }
        settings["hooks"] = hooks.isEmpty ? nil : hooks
    }

    /// Le groupe sans nos hooks ; nil s'il ne reste rien.
    private static func withoutOurs(_ group: Any) -> Any? {
        guard var group = group as? [String: Any], let hooks = group["hooks"] as? [Any] else { return group }
        let kept = hooks.filter { !isOurs($0) }
        if kept.count == hooks.count { return group }
        if kept.isEmpty { return nil }
        group["hooks"] = kept
        return group
    }

    /// Comme le `if original:` de Python.
    private static func isTruthy(_ value: Any?) -> Bool {
        switch value {
        case nil, is NSNull: false
        case let text as String: !text.isEmpty
        case let list as [Any]: !list.isEmpty
        case let object as [String: Any]: !object.isEmpty
        case let number as NSNumber: number != 0
        default: true
        }
    }

    private func load() throws -> [String: Any] {
        let url = settingsURL
        let manager = FileManager.default
        // Une boucle de liens ou un fichier illisible : on ne touche à rien.
        let isLink = (try? manager.destinationOfSymbolicLink(atPath: url.path)) != nil
        let data = manager.contents(atPath: url.path)
        if isLink || (data == nil && manager.fileExists(atPath: url.path)) {
            throw ClaudeSettingsError.invalidJSON(url.path)
        }
        guard let data else { return [:] }
        if data.isEmpty { return [:] }
        guard let object = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else {
            throw ClaudeSettingsError.invalidJSON(settingsURL.path)
        }
        guard let settings = object as? [String: Any] else { throw ClaudeSettingsError.unexpectedFormat(settingsURL.path) }
        return settings
    }

    /// Rien n'est écrit, ni sauvegardé, si les réglages n'ont pas changé.
    private func save(_ settings: [String: Any], before: [String: Any]) throws -> URL? {
        let manager = FileManager.default
        if NSDictionary(dictionary: settings).isEqual(to: before) && manager.fileExists(atPath: settingsURL.path) {
            return nil
        }
        try manager.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONSerialization.data(withJSONObject: settings, options: Self.writing) + Data("\n".utf8)
        guard manager.fileExists(atPath: settingsURL.path) else {
            try Store.write(data, to: settingsURL)
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backup = settingsURL.deletingLastPathComponent()
            .appendingPathComponent("\(settingsURL.lastPathComponent).ambre-\(formatter.string(from: Date()))")
        try? manager.removeItem(at: backup)  // même seconde : remplacée, comme shutil.copy2
        try manager.copyItem(at: settingsURL, to: backup)
        let mode = try manager.attributesOfItem(atPath: settingsURL.path)[.posixPermissions] as? Int ?? 0o600
        try Store.write(data, to: settingsURL, mode: mode_t(mode & 0o777))
        return backup
    }
}
