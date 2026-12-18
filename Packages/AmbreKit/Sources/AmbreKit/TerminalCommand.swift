import Foundation

public enum TerminalError: Error, LocalizedError, Equatable {
    case unknownApplication
    case failed(String)
    public var errorDescription: String? {
        switch self {
        case .unknownApplication: "Je ne sais pas dans quelle application tourne cette session."
        case .failed(let message): message
        }
    }
}

/// Construit la commande macOS qui montre une session ou la reprend.
/// Les valeurs passent en arguments à AppleScript, jamais dans le code.
public enum TerminalCommand {
    static let terminal = "com.apple.Terminal"
    static let iterm = "com.googlecode.iterm2"
    static let editors: Set<String> = [
        "com.microsoft.VSCode",
        "com.todesktop.230313mzl4w4u92",  // Cursor
        "com.exafunction.windsurf",
        "dev.zed.Zed",
    ]
    static let osascript = "/usr/bin/osascript"
    static let open = "/usr/bin/open"

    static let focusTerminal = """

    on run argv
      tell application id "\(terminal)"
        repeat with aWindow in windows
          repeat with aTab in tabs of aWindow
            if tty of aTab is (item 1 of argv) then
              set selected of aTab to true
              set index of aWindow to 1
            end if
          end repeat
        end repeat
        activate
      end tell
    end run

    """

    static let focusITerm = """

    on run argv
      tell application id "\(iterm)"
        repeat with aWindow in windows
          repeat with aTab in tabs of aWindow
            repeat with aSession in sessions of aTab
              if tty of aSession is (item 1 of argv) then
                select aWindow
                select aTab
                select aSession
              end if
            end repeat
          end repeat
        end repeat
        activate
      end tell
    end run

    """

    static let runInTerminal = """

    on run argv
      tell application id "\(terminal)"
        do script (item 1 of argv)
        activate
      end tell
    end run

    """

    static let runInITerm = """

    on run argv
      tell application id "\(iterm)"
        set newWindow to (create window with default profile)
        tell current session of newWindow to write text (item 1 of argv)
        activate
      end tell
    end run

    """

    /// Arguments complets : le premier est l'exécutable.
    public static func make(for session: Session, ended: Bool) throws -> [String] {
        if ended, let tool = session.tool {
            throw TerminalError.failed("« Reprendre » ne marche qu'avec Claude Code, pas avec \(tool.displayName).")
        }
        return ended ? resume(session) : try focus(session)
    }

    public static func run(_ arguments: [String]) throws {
        guard let executable = arguments.first else { throw TerminalError.failed("Commande vide.") }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = Array(arguments.dropFirst())
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw TerminalError.failed(message.isEmpty ? "macOS a refusé l'ouverture." : message)
        }
    }

    /// Même résultat que `shlex.quote` de Python.
    public static func shellQuote(_ text: String) -> String {
        if text.isEmpty { return "''" }
        let safe = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789@%+=:,./_-")
        if text.allSatisfy(safe.contains) { return text }
        return "'" + text.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
    }

    private static func resume(_ session: Session) -> [String] {
        let script = session.bundleId == iterm ? runInITerm : runInTerminal
        let command = "cd \(shellQuote(session.cwd)) && claude --resume \(shellQuote(session.id))"
        return [osascript, "-e", script, command]
    }

    private static func focus(_ session: Session) throws -> [String] {
        let bundleId = session.bundleId ?? ""
        let valid = !bundleId.isEmpty && bundleId.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
        guard valid else { throw TerminalError.unknownApplication }
        if editors.contains(bundleId) { return [open, "-b", bundleId, session.cwd] }
        let scripts = [terminal: focusTerminal, iterm: focusITerm]
        if let script = scripts[bundleId], let tty = session.tty, !tty.isEmpty {
            return [osascript, "-e", script, tty]
        }
        return [open, "-b", bundleId]
    }
}
