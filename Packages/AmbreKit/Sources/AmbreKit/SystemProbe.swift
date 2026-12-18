import Foundation

public struct ProcessFacts: Sendable {
    public var pid: Int32
    public var started: String
    public var tty: String?
}

private final class ProcessBox: @unchecked Sendable {
    let process: Process
    init(_ process: Process) { self.process = process }
}

/// Lance un programme ; nil s'il ne démarre pas ou dépasse le délai (il est alors tué).
func runProcess(_ url: URL, _ arguments: [String], environment: [String: String]? = nil,
                timeout: TimeInterval = 3) -> (status: Int32, output: String)? {
    let process = Process()
    process.executableURL = url
    process.arguments = arguments
    if let environment { process.environment = environment }
    let pipe = Pipe()
    process.standardOutput = pipe
    process.standardError = FileHandle.nullDevice
    do { try process.run() } catch { return nil }
    let box = ProcessBox(process)
    let timedOut = LockedFlag()
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
        if box.process.isRunning {
            timedOut.set(); box.process.terminate()
            Thread.sleep(forTimeInterval: 0.5)
            if box.process.isRunning { kill(box.process.processIdentifier, SIGKILL) }
        }
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    if timedOut.value { return nil }
    return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    func set() { lock.lock(); flag = true; lock.unlock() }
    var value: Bool { lock.lock(); defer { lock.unlock() }; return flag }
}

public enum SystemProbe {
    static let shells: Set<String> = ["sh", "bash", "zsh", "dash", "fish"]
    // Le fuseau est fixé pour que la date de lancement ne change pas en voyage.
    static let psEnvironment = ["PATH": "/bin:/usr/bin", "LC_ALL": "C", "TZ": "UTC"]

    struct Entry { var parent: Int32; var tty: String?; var started: String; var name: String }

    /// Premier ancêtre qui n'est pas un shell.
    public static func claudeProcess() -> ProcessFacts? {
        let processes = allProcesses()
        var pid = getppid()
        while let entry = processes[pid] {
            if !shells.contains(entry.name) {
                return ProcessFacts(pid: pid, started: entry.started, tty: entry.tty)
            }
            pid = entry.parent
        }
        return nil
    }

    /// Sans information fiable, la session est supposée active.
    public static func aliveSessions(_ sessions: [Session]) -> Set<String> {
        let processes = allProcesses()
        if processes.isEmpty { return Set(sessions.map(\.id)) }
        return Set(sessions.filter { session in
            guard let pid = session.pid, pid != 0 else { return true }
            return processes[pid]?.started == session.started
        }.map(\.id))
    }

    public static func gitSummary(cwd: String, git: URL? = SystemProbe.gitExecutable())
        -> (branch: String?, changedFiles: Int)? {
        guard let git else { return nil }
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_OPTIONAL_LOCKS"] = "0"
        environment["LC_ALL"] = "C"
        guard let result = runProcess(git, ["-c", "core.fsmonitor=false", "-C", cwd, "status", "--porcelain", "--branch", "--ignore-submodules=all"],
                                      environment: environment), result.status == 0
        else { return nil }
        var lines = result.output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if lines.last == "" { lines.removeLast() }
        guard let header = lines.first else { return (nil, 0) }
        return (parseBranch(header), lines.count - 1)
    }

    public static func parseBranch(_ header: String) -> String? {
        var name = header.hasPrefix("## ") ? String(header.dropFirst(3)) : header
        if name.hasPrefix("HEAD (no branch)") { return nil }
        let prefix = "No commits yet on "
        if name.hasPrefix(prefix) { name = String(name.dropFirst(prefix.count)) }
        let branch = name.components(separatedBy: "...")[0].components(separatedBy: " ")[0]
        return branch.isEmpty ? nil : branch
    }

    /// Sans outils Apple, /usr/bin/git est un faux qui ouvre une fenêtre d'installation.
    public static func gitExecutable(
        path: String = ProcessInfo.processInfo.environment["PATH"] ?? "",
        developerToolsInstalled: () -> Bool = SystemProbe.developerToolsInstalled
    ) -> URL? {
        for directory in path.split(separator: ":") {
            let file = "\(directory)/git"
            guard FileManager.default.isExecutableFile(atPath: file) else { continue }
            if file == "/usr/bin/git" && !developerToolsInstalled() { continue }
            return URL(fileURLWithPath: file)
        }
        return nil
    }

    private static let developerTools: Bool =
        runProcess(URL(fileURLWithPath: "/usr/bin/xcode-select"), ["-p"])?.status == 0

    /// Calculé une seule fois par processus.
    public static func developerToolsInstalled() -> Bool { developerTools }

    static func allProcesses() -> [Int32: Entry] {
        guard let result = runProcess(URL(fileURLWithPath: "/bin/ps"),
                                      ["-axo", "pid=,ppid=,tty=,lstart=,comm="],
                                      environment: psEnvironment) else { return [:] }
        var processes: [Int32: Entry] = [:]
        for line in result.output.split(separator: "\n") {
            if let (pid, entry) = parseProcess(String(line)) { processes[pid] = entry }
        }
        return processes
    }

    static func parseProcess(_ line: String) -> (Int32, Entry)? {
        let fields = line.split(separator: " ", maxSplits: 8, omittingEmptySubsequences: true)  // « lstart » : cinq colonnes
        guard fields.count == 9, let pid = Int32(fields[0]), let parent = Int32(fields[1]) else { return nil }
        let tty = String(fields[2])
        let command = fields[8].trimmingCharacters(in: .whitespaces)
        let name = String(command.split(separator: "/", omittingEmptySubsequences: false).last ?? "")
            .drop { $0 == "-" }
        return (pid, Entry(parent: parent, tty: tty.hasPrefix("?") ? nil : "/dev/\(tty)",
                           started: fields[3...7].joined(separator: " "), name: String(name)))
    }
}
