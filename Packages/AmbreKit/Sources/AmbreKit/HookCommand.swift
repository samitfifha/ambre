import Foundation

/// Les commandes de l'exécutable `ambre-hook`, lancé par Claude Code.
public enum HookCommand {
    static let processEvents: Set<String> = ["SessionStart", "UserPromptSubmit"]
    static let gitEvents: Set<String> = ["SessionStart", "Stop", "StopFailure"]  // hooks asynchrones seulement

    public static func main(_ arguments: [String]) -> Int32 {
        signal(SIGPIPE, SIG_IGN)  // un enfant qui ferme son entrée ne doit pas nous tuer
        func input() -> Data { (try? FileHandle.standardInput.readToEnd()) ?? Data() }
        switch arguments.dropFirst().first {
        case "hook":
            let flag = arguments.firstIndex(of: "--outil").map { arguments.index(after: $0) }
            hook(input(), tool: Tool(argument: flag.flatMap { $0 < arguments.endIndex ? arguments[$0] : nil }))
            return 0  // toujours 0 : un autre code pourrait gêner Claude Code
        case "statusline":
            return statusLine(input())
        default:
            FileHandle.standardError.write(Data("Commandes : hook, statusline\n".utf8))
            return 64
        }
    }

    static func hook(_ input: Data, tool: Tool = .claude) {
        guard let event = (try? JSONDecoder().decode(HookEvent.self, from: input)).map(tool.translate),
              let id = event.sessionId, let store = try? Store() else { return }
        let now = Date().timeIntervalSince1970
        let facts = processEvents.contains(event.name ?? "") ? SystemProbe.claudeProcess() : nil
        let environment = ProcessInfo.processInfo.environment
        // herdr ne transmet pas __CFBundleIdentifier ; ses terminaux portent HC_TERMINAL_ID.
        let bundle = processEvents.contains(event.name ?? "")
            ? (environment["HC_TERMINAL_ID"] != nil ? "dev.herdr.app" : environment["__CFBundleIdentifier"]) : nil

        try? store.updateSession(id) { stored in
            var session = SessionRules.apply(event, to: stored ?? .new(id: id, cwd: event.cwd ?? ""), now: now)
            if let facts { session.pid = facts.pid; session.started = facts.started; session.tty = facts.tty }
            if processEvents.contains(event.name ?? "") { session.bundleId = bundle }
            session.tool = tool == .claude ? nil : tool
            return session.ended && session.lastPrompt.isEmpty ? nil : session  // jamais utilisée
        }
        if gitEvents.contains(event.name ?? ""), let git = SystemProbe.gitSummary(cwd: event.cwd ?? "") {
            // Après l'état, car git peut être lent.
            try? store.updateSession(id) { stored in
                guard var session = stored else { return nil }
                session.branch = git.branch; session.changedFiles = git.changedFiles
                return session
            }
        }
    }

    static func statusLine(_ input: Data) -> Int32 {
        let store = try? Store()
        let payload = try? JSONDecoder().decode(JSONValue.self, from: input)
        let now = Date().timeIntervalSince1970
        if let payload, let store {
            try? store.updateLimits {
                let merged = LimitRules.merge(old: $0, new: payload["rate_limits"], now: now)
                let first = !FileManager.default.fileExists(
                    atPath: HistoryFiles.fileURL(kind: "limites", at: now, in: store.historyURL).path)
                if first || LimitRules.worthRecording(old: $0, new: merged) {  // perdu en cas d'erreur, sans plus
                    try? HistoryFiles.append(LimitReading(t: now, limits: merged), kind: "limites", at: now, in: store.historyURL)
                }
                return merged
            }
        }
        let line = store.flatMap { ClaudeSettings(store: $0).originalStatusLine() }
        if let command = line?["command"]?.string, !command.isEmpty { return runOriginal(command, input) }

        let limits = store?.limits() ?? [:]
        // Comme le prototype : une fenêtre échue est affichée aussi.
        var parts = [("five_hour", "5 h"), ("seven_day", "semaine")].compactMap { name, label in
            limits[name].map { "\(label) : \(Int($0.usedPercentage.rounded(.toNearestOrEven))) %" }
        }
        if case .number(let context)? = payload?["context_window"]?["used_percentage"] {
            parts.append("contexte : \(Int(context.rounded(.toNearestOrEven))) %")
        }
        print(parts.joined(separator: " · "))
        return 0
    }

    private static func runOriginal(_ command: String, _ input: Data) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        let pipe = Pipe()
        process.standardInput = pipe
        do { try process.run() } catch { return 1 }
        try? pipe.fileHandleForWriting.write(contentsOf: input)
        try? pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
