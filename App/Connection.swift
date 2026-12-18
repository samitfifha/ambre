import AmbreKit
import AppKit
import Foundation
import Observation

/// Branche Ambre à Claude Code, vérifie l'emplacement des hooks au lancement et migre le prototype.
@MainActor @Observable
final class Connection {
    enum Status: Equatable { case notInApplications, disconnected, connected, failed(String) }

    static let migrationText = "Autorise une fois Ambre à piloter ton terminal quand macOS te le demandera."
    nonisolated static let prototypeIdentifier = "local.claude-feu"
    /// L'app avant son renommage en Ambre.
    nonisolated static let oldIdentifier = "io.github.samitfifha.claude-feu"

    private(set) var status = Status.disconnected
    private(set) var migrationNotice: String?
    @ObservationIgnored private var busy = false

    /// Chemins injectables : les valeurs par défaut sont celles de la production.
    struct Paths: Sendable {
        var home: URL
        var storeRoot: URL
        var settingsURL: URL
        var bundlePath: String
        var systemApplications = URL(fileURLWithPath: "/Applications")

        var hook: URL { URL(fileURLWithPath: bundlePath).appendingPathComponent("Contents/MacOS/ambre-hook") }
        // Toujours sous `home` : AMBRE_HOME ne doit jamais désigner un dossier à supprimer.
        var prototypeEngine: URL { home.appendingPathComponent(".claude-feu/engine") }
        var prototypeApp: URL { home.appendingPathComponent("Applications/Claude Feu.app") }

        /// Un chemin qui commence par `/Applications/` ou `~/Applications/`.
        var inApplications: Bool {
            let path = URL(fileURLWithPath: bundlePath).standardizedFileURL.path
            return path.hasPrefix("/Applications/") || path.hasPrefix(home.standardizedFileURL.path + "/Applications/")
        }
    }

    let paths: Paths

    init(home: URL = FileManager.default.homeDirectoryForCurrentUser,
         storeRoot: URL = Store.defaultRoot,
         settingsURL: URL = ClaudeSettings.defaultURL,
         bundlePath: String = Bundle.main.bundlePath) {
        paths = Paths(home: home, storeRoot: storeRoot, settingsURL: settingsURL, bundlePath: bundlePath)
    }

    func connect() {
        guard paths.inApplications else { status = .notInApplications; return }
        let paths = paths
        perform({ try Self.connect(paths) }) { [weak self] result in
            switch result {
            case .success(let (migrated, problems)): self?.connected(migrated: migrated, problems: problems)
            case .failure(let error):
                self?.status = .failed(error.localizedDescription)
            }
        }
    }

    private func connected(migrated: Bool, problems: [String]) {
        status = .connected
        let lines = (migrated ? [Self.migrationText] : []) + problems
        if !lines.isEmpty { migrationNotice = lines.joined(separator: "\n") }
    }

    func disconnect() {
        let paths = paths
        perform({ try Self.eachTool(paths) { _ = try $0.uninstall() } }) { [weak self] result in
            switch result {
            case .success(let problems):
                self?.status = paths.inApplications ? .disconnected : .notInApplications
                if !problems.isEmpty { self?.migrationNotice = problems.joined(separator: "\n") }
            case .failure(let error): self?.status = .failed(error.localizedDescription)
            }
        }
    }

    /// Réinstalle si des hooks de l'app existent chez Claude : ils pointent peut-être ailleurs (app déplacée),
    /// ou Claude Code a changé de version. `install` n'écrit rien quand rien ne change.
    /// Branché = tous les outils présents : Codex ou Gemini installé après coup est branché ici.
    /// Les hooks du prototype seuls ne comptent pas : la migration passe par « Brancher ».
    func checkOnLaunch() {
        guard paths.inApplications else { status = .notInApplications; return }
        let paths = paths
        // Une app mise à jour n'a pas repassé par « Brancher » : connect retire aussi la quarantaine et l'ancienne app.
        perform({ () throws -> (Bool, [String])? in
            try Self.settings(paths).hasAppHooks() ? try Self.connect(paths) : nil
        }) { [weak self] result in
            switch result {
            case .success(nil): self?.status = .disconnected
            case .success(let (migrated, problems)?): self?.connected(migrated: migrated, problems: problems)
            case .failure(let error): self?.status = .failed(error.localizedDescription)
            }
        }
    }

    /// Hors du fil principal ; un appel qui arrive pendant un autre est ignoré.
    private func perform<T: Sendable>(_ work: @escaping @Sendable () throws -> T,
                                      then finish: @escaping @MainActor (Result<T, any Error>) -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            let result = await Task.detached { Result { try work() } }.value
            busy = false
            finish(result)
        }
    }

    nonisolated private static func settings(_ paths: Paths, _ tool: Tool = .claude) throws -> ClaudeSettings {
        ClaudeSettings(settingsURL: tool == .claude ? paths.settingsURL : tool.settingsURL(home: paths.home),
                       store: try Store(root: paths.storeRoot), tool: tool)
    }

    /// Claude toujours, Codex et Gemini s'ils sont installés. Seul un échec chez Claude est fatal ;
    /// ceux des autres outils sont retournés (« Gemini : … ») pour être affichés sans bloquer le reste.
    nonisolated static func eachTool(_ paths: Paths, _ body: (ClaudeSettings) throws -> Void) throws -> [String] {
        try body(try settings(paths))
        return Tool.allCases.filter { $0 != .claude && $0.folderExists(home: paths.home) }.compactMap { tool in
            do { try body(try settings(paths, tool)); return nil } catch {
                return "\(tool.displayName) : \(error.localizedDescription)"
            }
        }
    }

    nonisolated private static func installAll(_ paths: Paths) throws -> [String] {
        let version = ClaudeSettings.claudeVersion()
        return try eachTool(paths) { _ = try $0.install(hook: paths.hook, claudeVersion: version) }
    }

    /// Vrai si quelque chose du prototype a été supprimé, et les échecs des autres outils.
    nonisolated private static func connect(_ paths: Paths) throws -> (Bool, [String]) {
        unquarantine(paths)
        let problems = try installAll(paths)
        return (try migrate(paths), problems)
    }

    /// L'utilisateur a déjà accepté d'ouvrir l'app : sans quarantaine, macOS ne bloque pas le hook.
    nonisolated private static func unquarantine(_ paths: Paths) {
        _ = try? runQuietly("/usr/bin/xattr", ["-dr", "com.apple.quarantine", paths.bundlePath])
    }

    nonisolated static func migrate(_ paths: Paths, quitOld: () -> Void = quitPrototype) throws -> Bool {
        var migrated = try remove(paths.prototypeEngine)
        // Jamais l'app en cours. shortcut: macOS peut garder une entrée d'ouverture au démarrage périmée ;
        // à retirer à la main dans Réglages Système → Général → Ouverture.
        let oldApps = [(paths.prototypeApp, prototypeIdentifier),
                       (paths.prototypeApp, oldIdentifier),
                       (paths.systemApplications.appendingPathComponent("Claude Feu.app"), oldIdentifier)]
        for (old, identifier) in oldApps {
            let info = NSDictionary(contentsOf: old.appendingPathComponent("Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == identifier,
                  old.resolvingSymlinksInPath().path != URL(fileURLWithPath: paths.bundlePath).resolvingSymlinksInPath().path
            else { continue }
            quitOld()
            migrated = try remove(old) || migrated
        }
        return migrated
    }

    nonisolated private static func quitPrototype() {
        let running = [prototypeIdentifier, oldIdentifier]
            .flatMap { NSRunningApplication.runningApplications(withBundleIdentifier: $0) }
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        running.forEach { $0.terminate() }
        for _ in 0..<20 where running.contains(where: { !$0.isTerminated }) { Thread.sleep(forTimeInterval: 0.1) }
        running.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
    }

    /// Vrai si l'élément a été supprimé ; un élément déjà absent n'est pas une erreur.
    nonisolated private static func remove(_ url: URL) throws -> Bool {
        do {
            try FileManager.default.removeItem(at: url)
            return true
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return false
        }
    }

    nonisolated private static func runQuietly(_ executable: String, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
