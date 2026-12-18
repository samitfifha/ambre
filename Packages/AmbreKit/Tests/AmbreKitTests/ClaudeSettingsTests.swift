import Foundation
import Testing
@testable import AmbreKit

/// Un dossier « feu l'essai » : l'espace et l'apostrophe éprouvent les guillemets.
private struct Sandbox {
    let home: URL
    let settingsURL: URL
    let store: Store
    let settings: ClaudeSettings

    init(tool: Tool = .claude) throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("feu l'essai \(UUID().uuidString)").resolvingSymlinksInPath()
        settingsURL = tool.settingsURL(home: home)
        try FileManager.default.createDirectory(at: settingsURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        store = try Store(root: home.appendingPathComponent(".ambre"))
        settings = ClaudeSettings(settingsURL: settingsURL, store: store, tool: tool)
    }

    func hook(_ name: String) -> URL {
        home.appendingPathComponent("\(name)/Ambre.app/Contents/MacOS/ambre-hook")
    }

    func write(_ object: Any) throws {
        try JSONSerialization.data(withJSONObject: object).write(to: settingsURL)
    }

    func read() throws -> NSDictionary {
        try JSONSerialization.jsonObject(with: Data(contentsOf: settingsURL)) as! NSDictionary
    }

    /// Toutes les commandes des hooks, groupées par événement.
    func commands() throws -> [String: [String]] {
        let hooks = try read()["hooks"] as? [String: [[String: Any]]] ?? [:]
        return hooks.mapValues { groups in
            groups.flatMap { ($0["hooks"] as? [[String: Any]] ?? []).compactMap { $0["command"] as? String } }
        }
    }
}

private let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest", "PostToolUse",
                      "PostToolUseFailure", "PostToolBatch", "SubagentStop", "Stop", "StopFailure",
                      "Notification", "SessionEnd"]

@Test func installPreservesAndUninstallRestores() throws {
    let box = try Sandbox()
    let original: [String: Any] = [
        "model": "opus", "note": "é",
        "hooks": ["Stop": [["hooks": [["type": "command", "command": "say fini"]]]]],
        "statusLine": ["type": "command", "command": "cat | wc -c", "padding": 2],
    ]
    try box.write(original)
    let hook = box.hook("A")
    #expect(try box.settings.install(hook: hook, claudeVersion: [2, 1, 400]) != nil)
    // Réinstaller ne duplique rien, et sans changement rien n'est réécrit ni sauvegardé.
    #expect(try box.settings.install(hook: hook, claudeVersion: [2, 1, 400]) == nil)
    let installed = try box.read()
    let stop = (installed["hooks"] as! [String: [Any]])["Stop"]!
    #expect(stop.count == 2)
    #expect((stop[0] as! NSDictionary) == ((original["hooks"] as! [String: [Any]])["Stop"]![0] as! NSDictionary))
    #expect(installed["note"] as? String == "é")
    #expect(try String(contentsOf: box.settingsURL, encoding: .utf8).contains("\"é\""))
    let backups = try FileManager.default.contentsOfDirectory(atPath: box.settingsURL.deletingLastPathComponent().path)
        .filter { $0.hasPrefix("settings.json.ambre-") }
    #expect(backups.count == 1)
    #expect(box.settings.isInstalled(hook: hook))
    #expect(box.settings.originalStatusLine() == ["type": "command", "command": "cat | wc -c", "padding": .number(2)])

    #expect(try box.settings.uninstall() != nil)
    #expect(try box.read() == original as NSDictionary)
    #expect(!box.settings.isInstalled(hook: hook))
}

@Test func installWritesQuotedCommandsAndEvents() throws {
    let box = try Sandbox()
    let hook = box.hook("A")
    #expect(try box.settings.install(hook: hook, claudeVersion: [2, 1, 335]) == nil)  // pas de fichier, pas de sauvegarde
    let quoted = TerminalCommand.shellQuote(hook.path)
    #expect(quoted.hasPrefix("'"))
    let commands = try box.commands()
    #expect(Set(commands.keys) == Set(events + ["Interrupt"]))
    for (_, list) in commands { #expect(list == ["\(quoted) hook >/dev/null 2>&1 || true"]) }
    let settings = try box.read()
    #expect((settings["statusLine"] as? NSDictionary) == ["type": "command", "command": "\(quoted) statusline"])
    let hooks = settings["hooks"] as! [String: [[String: Any]]]
    #expect(hooks["Notification"]![0]["matcher"] as? String
        == "permission_prompt|elicitation_dialog|elicitation_url_dialog|idle_prompt")
    #expect(hooks["Stop"]![0]["matcher"] == nil)
    let stop = (hooks["Stop"]![0]["hooks"] as! [[String: Any]])[0]
    #expect(stop["async"] as? Bool == true && stop["timeout"] == nil)
    for event in ["SessionEnd", "Interrupt"] {
        let entry = (hooks[event]![0]["hooks"] as! [[String: Any]])[0]
        #expect(entry["timeout"] as? Int == 5 && entry["async"] == nil)
    }
    #expect(box.settings.originalStatusLine() == nil)
    let mode = try FileManager.default.attributesOfItem(atPath: box.settingsURL.path)[.posixPermissions] as? Int
    #expect(mode == 0o600)
}

@Test func interruptNeedsRecentClaude() throws {
    for version in [nil, [2, 1, 334], [2, 1]] as [[Int]?] {
        let box = try Sandbox()
        _ = try box.settings.install(hook: box.hook("A"), claudeVersion: version)
        #expect(try box.commands()["Interrupt"] == nil)
    }
}

@Test func invalidSettingsAreLeftUntouched() throws {
    let cases: [(String, String)] = [
        ("{ // commentaire\n}", "n'est pas un JSON valide ; rien n'a été modifié."),
        ("[1]", "a un format inattendu ; rien n'a été modifié."),
        ("{\"hooks\": []}", "La partie « hooks » des réglages a un format inattendu."),
        ("{\"hooks\": {\"Stop\": {}}}", "Le hook « Stop » a un format inattendu."),
    ]
    for (text, message) in cases {
        let box = try Sandbox()
        try text.write(to: box.settingsURL, atomically: false, encoding: .utf8)
        for action in [{ _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil) },
                       { _ = try box.settings.uninstall() }] {
            do {
                try action()
                Issue.record("aucune erreur pour \(text)")
            } catch {
                #expect("\(error)".hasSuffix(message))
                #expect(error.localizedDescription.hasSuffix(message))
            }
        }
        #expect(try String(contentsOf: box.settingsURL, encoding: .utf8) == text)
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.settingsURL.deletingLastPathComponent().path)
            == ["settings.json"])
        #expect(!box.settings.isInstalled(hook: box.hook("A")))
    }
    let box = try Sandbox()
    do {
        try "{".write(to: box.settingsURL, atomically: false, encoding: .utf8)
        _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
        Issue.record("aucune erreur pour {")
    } catch {
        #expect("\(error)" == "\(box.settingsURL.path) n'est pas un JSON valide ; rien n'a été modifié.")
    }
}

@Test func unreadableSettingsAreLeftUntouched() throws {
    let box = try Sandbox()
    try "{\"model\": \"opus\"}".write(to: box.settingsURL, atomically: false, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: box.settingsURL.path)
    defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: box.settingsURL.path) }
    for action in [{ _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil) },
                   { _ = try box.settings.uninstall() }] {
        #expect(throws: ClaudeSettingsError.invalidJSON(box.settingsURL.path)) { try action() }
    }
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: box.settingsURL.path)
    #expect(try String(contentsOf: box.settingsURL, encoding: .utf8) == "{\"model\": \"opus\"}")
    #expect(try FileManager.default.contentsOfDirectory(atPath: box.settingsURL.deletingLastPathComponent().path)
        == ["settings.json"])
}

@Test func linkLoopIsLeftUntouched() throws {
    let box = try Sandbox()
    try FileManager.default.createSymbolicLink(atPath: box.settingsURL.path, withDestinationPath: "settings.json")
    #expect(throws: ClaudeSettingsError.self) { try box.settings.install(hook: box.hook("A"), claudeVersion: nil) }
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: box.settingsURL.path) == "settings.json")
}

@Test func danglingLinkIsKept() throws {
    let box = try Sandbox()
    let folder = box.home.appendingPathComponent("dotfiles")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(atPath: box.settingsURL.path, withDestinationPath: "../dotfiles/claude.json")
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    #expect(try FileManager.default.destinationOfSymbolicLink(atPath: box.settingsURL.path) == "../dotfiles/claude.json")
    let written = try JSONSerialization.jsonObject(with: Data(contentsOf: folder.appendingPathComponent("claude.json")))
    #expect((written as? NSDictionary)?["hooks"] != nil)
}

@Test func uninstallRestoresAnyTruthyOriginal() throws {
    let box = try Sandbox()
    try box.write(["statusLine": "bun x"])
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    #expect(box.settings.originalStatusLine() == "bun x")
    _ = try box.settings.uninstall()
    #expect(try box.read() == ["statusLine": "bun x"])
}

@Test func emptyFileIsAnEmptyObject() throws {
    let box = try Sandbox()
    try Data().write(to: box.settingsURL)
    #expect(try box.settings.install(hook: box.hook("A"), claudeVersion: nil) != nil)
    #expect(box.settings.isInstalled(hook: box.hook("A")))
}

@Test func symbolicLinkIsKept() throws {
    let box = try Sandbox()
    let real = box.home.appendingPathComponent("dotfiles.json")
    try "{}".write(to: real, atomically: false, encoding: .utf8)
    try FileManager.default.createSymbolicLink(at: box.settingsURL, withDestinationURL: real)
    try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: real.path)
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    let type = try FileManager.default.attributesOfItem(atPath: box.settingsURL.path)[.type] as? FileAttributeType
    #expect(type == .typeSymbolicLink)
    let written = try JSONSerialization.jsonObject(with: Data(contentsOf: real)) as! NSDictionary
    #expect(written["hooks"] != nil)
    #expect(try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o644)
}

@Test func uninstallWithoutSettingsDoesNothing() throws {
    let box = try Sandbox()
    #expect(try box.settings.uninstall() == nil)
    #expect(!FileManager.default.fileExists(atPath: box.settingsURL.path))
}

@Test func migratesPrototypeHooks() throws {
    let box = try Sandbox()
    let quotedEngine = "/usr/bin/python3 -I '/x/feu l/.claude-feu/engine'"
    let plainEngine = "/usr/bin/python3 -I /Users/x/.claude-feu/engine"
    try box.write([
        "hooks": [
            "Stop": [["hooks": [["type": "command", "command": "say fini"],
                                ["type": "command", "command": "\(quotedEngine) hook >/dev/null 2>&1 || true", "async": true]]]],
            "UserPromptSubmit": [["hooks": [["type": "command", "command": "\(plainEngine) hook >/dev/null 2>&1 || true"]]]],
            "SessionEnd": [["hooks": [["type": "command", "command": "\(quotedEngine) hook >/dev/null 2>&1 || true", "timeout": 5]]]],
        ],
        "statusLine": ["type": "command", "command": "\(plainEngine) statusline"],
    ])
    let config = ["original_status_line": ["type": "command", "command": "bun x"]]
    try JSONSerialization.data(withJSONObject: config).write(to: box.store.configURL)
    let bun: JSONValue = ["type": "command", "command": "bun x"]

    let hook = box.hook("A")
    _ = try box.settings.install(hook: hook, claudeVersion: nil)
    let commands = try box.commands()
    #expect(!commands.values.joined().contains { $0.contains(".claude-feu/engine") })
    #expect(commands["Stop"]?.first == "say fini")
    #expect(events.allSatisfy { commands[$0]?.filter { $0.contains("ambre-hook") }.count == 1 })
    #expect(box.settings.originalStatusLine() == bun)
    #expect(box.settings.isInstalled(hook: hook))

    _ = try box.settings.uninstall()
    let after = try box.read()
    #expect((after["statusLine"] as? NSDictionary) == ["type": "command", "command": "bun x"])
    #expect(try box.commands() == ["Stop": ["say fini"]])
}

@Test func prototypeIsNotInstalled() throws {
    let box = try Sandbox()
    try box.write(["statusLine": ["type": "command", "command": "/usr/bin/python3 -I /Users/x/.claude-feu/engine statusline"]])
    #expect(!box.settings.isInstalled(hook: box.hook("A")))
    try box.write(["model": "opus"])
    #expect(!box.settings.isInstalled(hook: box.hook("A")))
}

@Test func reinstallFromNewPathReplacesOld() throws {
    let box = try Sandbox()
    let a = box.hook("A"), b = box.hook("B")
    _ = try box.settings.install(hook: a, claudeVersion: [2, 1, 400])
    _ = try box.settings.install(hook: b, claudeVersion: [2, 1, 400])
    let quotedB = TerminalCommand.shellQuote(b.path)
    for (_, list) in try box.commands() {
        #expect(list.count == 1 && list[0].hasPrefix(quotedB + " "))
    }
    #expect(try box.commands().count == events.count + 1)
    #expect(box.settings.isInstalled(hook: b))
    #expect(!box.settings.isInstalled(hook: a))
    #expect(box.settings.originalStatusLine() == nil)
}

@Test func claudeExecutableFoundOutsidePath() throws {
    let box = try Sandbox()
    let folder = box.home.appendingPathComponent("bin")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let fake = folder.appendingPathComponent("claude")
    try "#!/bin/sh\necho '2.1.400 (Claude Code)'\n".write(to: fake, atomically: false, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
    let missing = box.home.appendingPathComponent("absent/claude")
    let notExecutable = box.home.appendingPathComponent(".claude/settings.json")
    try "{}".write(to: notExecutable, atomically: false, encoding: .utf8)
    let silent = folder.appendingPathComponent("silent")
    try "#!/bin/sh\necho rien\n".write(to: silent, atomically: false, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: silent.path)
    #expect(ClaudeSettings.claudeVersion(candidates: [missing, notExecutable, silent, fake]) == [2, 1, 400])
    #expect(ClaudeSettings.claudeVersion(candidates: [missing]) == nil)

    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let candidates = ClaudeSettings.claudeCandidates.map(\.path)
    #expect(Array(candidates.prefix(3)) == ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"])
    #expect(candidates.contains("/usr/bin/claude"))
}

@Test func hasAppHooksIgnoresPrototypeAndPermissions() throws {
    let box = try Sandbox()
    try box.write([
        "permissions": ["allow": ["Bash(ambre-hook hook)"]],
        "hooks": ["Stop": [["hooks": [["type": "command",
                                       "command": "/usr/bin/python3 -I /Users/x/.claude-feu/engine hook"]]]]],
    ])
    #expect(!box.settings.hasAppHooks())
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    #expect(box.settings.hasAppHooks())
}

@Test func codexInstall() throws {
    let box = try Sandbox(tool: .codex)
    #expect(box.settingsURL.path.hasSuffix("/.codex/hooks.json"))
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    let commands = try box.commands()
    #expect(Set(commands.keys) == ["SessionStart", "UserPromptSubmit", "PreToolUse", "PermissionRequest",
                                   "PostToolUse", "Stop", "SessionEnd", "Interrupt"])
    #expect(commands.values.joined().allSatisfy { $0.contains(" hook --outil codex ") })
    #expect(try box.read()["statusLine"] == nil)
    #expect(!FileManager.default.fileExists(atPath: box.store.configURL.path))
}

@Test func geminiInstall() throws {
    let box = try Sandbox(tool: .gemini)
    #expect(box.settingsURL.path.hasSuffix("/.gemini/settings.json"))
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    #expect(Set(try box.commands().keys) == ["SessionStart", "BeforeAgent", "BeforeTool", "AfterTool",
                                             "AfterAgent", "Notification", "SessionEnd"])
    let hooks = try box.read()["hooks"] as! [String: [[String: Any]]]
    let entry = (hooks["AfterAgent"]![0]["hooks"] as! [[String: Any]])[0]
    #expect(entry["timeout"] as? Int == 5000 && entry["async"] == nil)
    #expect(try box.read()["statusLine"] == nil)
}

@Test func otherKeysKept() throws {
    let box = try Sandbox(tool: .gemini)
    try box.write(["general": ["vimMode": true]])
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    _ = try box.settings.uninstall()
    #expect(try box.read() == ["general": ["vimMode": true]] as NSDictionary)
}

@Test func uninstallWithoutFileCreatesNothing() throws {
    let box = try Sandbox(tool: .gemini)
    #expect(try box.settings.uninstall() == nil)
    #expect(!FileManager.default.fileExists(atPath: box.settingsURL.path))
}

@Test func geminiInstallIsIdempotent() throws {
    let box = try Sandbox(tool: .gemini)
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    #expect(try box.settings.install(hook: box.hook("A"), claudeVersion: nil) == nil)
    #expect(box.settings.isInstalled(hook: box.hook("A")))
}

@Test func oldNameHooksAreReplaced() throws {
    let box = try Sandbox()
    let old = "'/Applications/Claude Feu.app/Contents/MacOS/claude-feu-hook'"
    try box.write([
        "hooks": ["Stop": [["hooks": [["type": "command", "command": "\(old) hook >/dev/null 2>&1 || true", "async": true]]]]],
        "statusLine": ["type": "command", "command": "\(old) statusline"],
    ])
    #expect(box.settings.hasAppHooks())
    _ = try box.settings.install(hook: box.hook("A"), claudeVersion: nil)
    let text = try String(contentsOf: box.settingsURL, encoding: .utf8)
    #expect(!text.contains("claude-feu-hook"))
    #expect(try box.commands()["Stop"]?.count == 1)
}
