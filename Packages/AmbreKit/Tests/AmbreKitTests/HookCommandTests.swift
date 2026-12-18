import Foundation
import Testing
@testable import AmbreKit

private final class Marker {}

private struct Run { var status: Int32; var stdout: String; var stderr: String }

/// Un dossier « feu l'essai » par test ; HOME et AMBRE_HOME y sont enfermés.
private struct Sandbox {
    let home: URL
    var extraEnvironment: [String: String] = [:]
    var feu: URL { home.appendingPathComponent(".ambre") }
    var settings: URL { home.appendingPathComponent(".claude/settings.json") }
    var environment: [String: String] {
        ["PATH": "/usr/bin:/bin", "HOME": home.path, "AMBRE_HOME": feu.path].merging(extraEnvironment) { $1 }
    }

    init() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("feu l'essai \(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent(".claude"), withIntermediateDirectories: true)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }

    static var hookExecutable: URL {
        get throws {
            let beside = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent().appending(path: "ambre-hook")
            let fallback = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appending(path: ".build/debug/ambre-hook")
            for url in [beside, fallback] where FileManager.default.isExecutableFile(atPath: url.path) { return url }
            throw HookTestError.missing(beside.path)
        }
    }

    @discardableResult
    func run(_ executable: URL, _ arguments: [String], input: String? = nil) throws -> Run {
        let process = try launch(executable, arguments, stdout: Pipe(), stderr: Pipe(), input: input)
        let out = (process.standardOutput as! Pipe).fileHandleForReading.readDataToEndOfFile()
        let err = (process.standardError as! Pipe).fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Run(status: process.terminationStatus, stdout: String(decoding: out, as: UTF8.self),
                   stderr: String(decoding: err, as: UTF8.self))
    }

    func launch(_ executable: URL, _ arguments: [String], stdout: Any? = nil, stderr: Any? = nil,
                input: String? = nil) throws -> Process {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = home
        process.standardOutput = stdout
        process.standardError = stderr
        let pipe = Pipe()
        process.standardInput = pipe
        try process.run()
        if let input { pipe.fileHandleForWriting.write(Data(input.utf8)) }
        try? pipe.fileHandleForWriting.close()
        return process
    }

    func hook(_ name: String, session: String = "s1", cwd: String? = nil, tool: String? = nil,
              _ fields: [String: Any] = [:]) throws {
        let event = ["hook_event_name": name, "session_id": session, "cwd": cwd ?? home.path].merging(fields) { $1 }
        let input = String(decoding: try JSONSerialization.data(withJSONObject: event), as: UTF8.self)
        let result = try run(Self.hookExecutable, ["hook"] + (tool.map { ["--outil", $0] } ?? []), input: input)
        #expect(result.status == 0 && result.stdout.isEmpty && result.stderr.isEmpty)
    }

    func snapshot() throws -> Snapshot {
        let store = try Store(root: feu)
        let sessions = store.sessions()
        return SnapshotBuilder.build(sessions: sessions, limits: store.limits(),
                                     alive: SystemProbe.aliveSessions(sessions), now: Date().timeIntervalSince1970)
    }
}

private enum HookTestError: Error { case missing(String) }

struct HookCommandTests {
    @Test func sessionLife() throws {
        let box = try Sandbox(); defer { box.remove() }
        try box.hook("SessionStart", ["source": "startup"])
        try box.hook("UserPromptSubmit", ["prompt": "Ajoute un bouton"])
        let row = try #require(try box.snapshot().rows.first)
        #expect(row.state == .working && row.action == .open)
        try box.hook("PermissionRequest", ["tool_name": "Write", "tool_input": ["file_path": "a.py"]])
        let waiting = try box.snapshot()
        #expect(waiting.state == .waiting && waiting.waiting == 1)
        try box.hook("SessionEnd", ["reason": "other"])
        #expect(try box.snapshot().rows.first?.action == .resume)
    }

    @Test func geminiSessionLife() throws {
        let box = try Sandbox(); defer { box.remove() }
        try box.hook("BeforeAgent", session: "g1", cwd: "/tmp/p", tool: "gemini", ["prompt": "salut"])
        let session = try #require(try Store(root: box.feu).session("g1"))
        #expect(session.status == .working && session.tool == .gemini)
    }

    @Test func herdrSessionOpensHerdr() throws {
        var box = try Sandbox(); defer { box.remove() }
        // Serveur herdr lancé depuis iTerm : la variable d'iTerm traîne, mais c'est herdr qui montre la session.
        box.extraEnvironment = ["HC_TERMINAL_ID": "t4", "__CFBundleIdentifier": "com.googlecode.iterm2"]
        try box.hook("SessionStart", ["source": "startup"])
        let session = try #require(try Store(root: box.feu).session("s1"))
        #expect(session.bundleId == "dev.herdr.app")
        #expect(try TerminalCommand.make(for: session, ended: false) == ["/usr/bin/open", "-b", "dev.herdr.app"])
    }

    @Test func unusedSessionIsForgotten() throws {
        let box = try Sandbox(); defer { box.remove() }
        try box.hook("SessionStart", ["source": "startup"])
        try box.hook("SessionEnd", ["reason": "other"])
        #expect(try box.snapshot().rows.isEmpty)
    }

    @Test func filesArePrivate() throws {
        let box = try Sandbox(); defer { box.remove() }
        try box.hook("UserPromptSubmit", ["prompt": "secret"])
        func mode(_ url: URL) throws -> Int {
            try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
        }
        #expect(try mode(box.feu) == 0o700)
        #expect(try mode(box.feu.appendingPathComponent("sessions/s1.json")) == 0o600)
        #expect(try mode(box.feu.appendingPathComponent(".lock")) == 0o600)
    }

    @Test func badInputNeverFails() throws {
        let box = try Sandbox(); defer { box.remove() }
        for input in ["", "pas du json", "[]", "{}", #"{"session_id": "../../x"}"#] {
            let result = try box.run(Sandbox.hookExecutable, ["hook"], input: input)
            #expect(result.status == 0 && result.stdout.isEmpty && result.stderr.isEmpty, "entrée : \(input)")
        }
    }

    @Test func parallelHooksLoseNothing() throws {
        let box = try Sandbox(); defer { box.remove() }
        try box.hook("UserPromptSubmit", ["prompt": "x"])
        let processes = try (0..<12).map { index in
            let event = #"{"hook_event_name":"PermissionRequest","session_id":"s1","tool_name":"Write","tool_input":{"file_path":"\#(index)"}}"#
            return try box.launch(Sandbox.hookExecutable, ["hook"], input: event)
        }
        processes.forEach { $0.waitUntilExit() }
        #expect(try Store(root: box.feu).session("s1")?.pending.count == 12)
    }

    @Test func statusLineKeepsOriginalAndMergesLimits() throws {
        let box = try Sandbox(); defer { box.remove() }
        let original: [String: Any] = ["statusLine": ["type": "command", "command": "cat | wc -c", "padding": 2]]
        try JSONSerialization.data(withJSONObject: original).write(to: box.settings)
        let hook = try Sandbox.hookExecutable
        let store = try Store(root: box.feu)
        #expect(try ClaudeSettings(settingsURL: box.settings, store: store).install(hook: hook, claudeVersion: nil) != nil)

        let payload = #"{"rate_limits": {"five_hour": {"used_percentage": 51, "resets_at": \#(Date().timeIntervalSince1970 + 999)}}}"#
        let result = try box.run(hook, ["statusline"], input: payload)
        #expect(Int(result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) == payload.utf8.count)
        let gauge = try #require(try box.snapshot().limits.first)
        #expect(gauge.label == "5 h" && gauge.usedPercentage == 51)

        #expect(try ClaudeSettings(settingsURL: box.settings, store: store).uninstall() != nil)
        let restored = try JSONSerialization.jsonObject(with: Data(contentsOf: box.settings)) as? NSDictionary
        #expect(restored == original as NSDictionary)
    }

    @Test func statusLineWithoutOriginalPrintsLimits() throws {
        let box = try Sandbox(); defer { box.remove() }
        let payload = #"{"rate_limits": {"five_hour": {"used_percentage": 51, "resets_at": \#(Date().timeIntervalSince1970 + 999)}, "seven_day": {"used_percentage": 11, "resets_at": \#(Date().timeIntervalSince1970 + 999)}}, "context_window": {"used_percentage": 40}}"#
        let result = try box.run(Sandbox.hookExecutable, ["statusline"], input: payload)
        #expect(result.status == 0 && result.stdout == "5 h : 51 % · semaine : 11 % · contexte : 40 %\n")
    }

    @Test func statusLineRecordsLimitsOnce() throws {
        let box = try Sandbox(); defer { box.remove() }
        let reset = Date().timeIntervalSince1970 + 999
        func payload(_ used: Int) -> String { #"{"rate_limits": {"five_hour": {"used_percentage": \#(used), "resets_at": \#(reset)}}}"# }
        func lines() -> Int {
            let dir = box.feu.appendingPathComponent("historique")
            let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("limites-") }
            return files.reduce(0) { $0 + ((try? String(contentsOf: dir.appendingPathComponent($1), encoding: .utf8)) ?? "").split(separator: "\n").count }
        }
        for used in [51, 51, 52] { try box.run(Sandbox.hookExecutable, ["statusline"], input: payload(used)) }
        #expect(lines() == 2)  // 51, 51 (rien de neuf), 52
    }

    @Test func statusLineRecordsFirstReadingOfMonth() throws {
        let box = try Sandbox(); defer { box.remove() }
        let reset = Date().timeIntervalSince1970 + 999
        try Store(root: box.feu).updateLimits { _ in ["five_hour": LimitWindow(usedPercentage: 51, resetsAt: reset)] }
        let payload = #"{"rate_limits": {"five_hour": {"used_percentage": 51, "resets_at": \#(reset)}}}"#
        for _ in 0..<2 { try box.run(Sandbox.hookExecutable, ["statusline"], input: payload) }
        let dir = box.feu.appendingPathComponent("historique")
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix("limites-") }
        let count = files.reduce(0) { $0 + ((try? String(contentsOf: dir.appendingPathComponent($1), encoding: .utf8)) ?? "").split(separator: "\n").count }
        #expect(count == 1)  // le premier relevé du mois, pas le second
    }

    @Test func statusLinePrintsExpiredWindow() throws {
        let box = try Sandbox(); defer { box.remove() }
        let past = Date().timeIntervalSince1970 - 100
        try Store(root: box.feu).updateLimits { _ in ["five_hour": LimitWindow(usedPercentage: 51, resetsAt: past)] }
        // Charge invalide : rien n'est fusionné, donc la fenêtre échue reste en place.
        let result = try box.run(Sandbox.hookExecutable, ["statusline"], input: "pas du json")
        #expect(result.stdout == "5 h : 51 %\n")
    }

    @Test func installedHookCommandRunsInAShell() throws {
        let box = try Sandbox(); defer { box.remove() }
        let macOS = box.home.appendingPathComponent("Ambre.app/Contents/MacOS")
        try FileManager.default.createDirectory(at: macOS, withIntermediateDirectories: true)
        let hook = macOS.appendingPathComponent("ambre-hook")
        try FileManager.default.copyItem(at: Sandbox.hookExecutable, to: hook)

        let store = try Store(root: box.feu)
        _ = try ClaudeSettings(settingsURL: box.settings, store: store).install(hook: hook, claudeVersion: nil)
        let json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: box.settings)) as? [String: Any])
        let groups = try #require((json["hooks"] as? [String: Any])?["UserPromptSubmit"] as? [[String: Any]])
        let entry = try #require((groups.first?["hooks"] as? [[String: Any]])?.first)
        let command = try #require(entry["command"] as? String)

        // Claude Code lance cette commande en asynchrone ; ici sh la rend synchrone.
        let event = #"{"hook_event_name":"UserPromptSubmit","session_id":"s1","cwd":"/p/site-web","prompt":"x"}"#
        let result = try box.run(URL(fileURLWithPath: "/bin/sh"), ["-c", command], input: event)
        #expect(result.status == 0)
        #expect(try box.snapshot().rows.map(\.project) == ["site-web"])
    }
}
