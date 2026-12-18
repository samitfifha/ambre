import Foundation

public enum StoreError: Error, Equatable { case invalidSessionID, io(Int32) }

/// Un fichier JSON par session, lisible par l'utilisateur seul. Même disposition que le prototype.
public final class Store: Sendable {
    private let root: URL
    private let sessionsDir: URL

    public static var defaultRoot: URL {
        if let home = ProcessInfo.processInfo.environment["AMBRE_HOME"], !home.isEmpty {
            return URL(fileURLWithPath: home)
        }
        return adoptOldFolder(home: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// L'app s'appelait Claude Feu : `~/.claude-feu` devient `~/.ambre` au premier accès, jamais par-dessus.
    static func adoptOldFolder(home: URL) -> URL {
        let root = home.appendingPathComponent(".ambre")
        if !FileManager.default.fileExists(atPath: root.path) {
            try? FileManager.default.moveItem(at: home.appendingPathComponent(".claude-feu"), to: root)
        }
        return root
    }

    public var historyURL: URL { root.appendingPathComponent("historique") }
    public var configURL: URL { root.appendingPathComponent("config.json") }
    public var widgetURL: URL { root.appendingPathComponent("widget.json") }
    private var limitsURL: URL { sessionsDir.appendingPathComponent("limits.state") }

    public init(root: URL = Store.defaultRoot) throws {
        self.root = root
        sessionsDir = root.appendingPathComponent("sessions")
        for folder in [root, sessionsDir] {
            try FileManager.default.createDirectory(
                at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
    }

    public func sessions() -> [Session] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: sessionsDir, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension == "json" }.compactMap { Self.read(Session.self, $0) }
    }

    public func session(_ id: String) throws -> Session? { Self.read(Session.self, try path(id)) }

    /// Applique `change` sous verrou. Un résultat nil supprime la session.
    public func updateSession(_ id: String, _ change: (Session?) -> Session?) throws {
        let url = try path(id)
        try locked {
            if let result = change(Self.read(Session.self, url)) {
                try Self.write(result, to: url)
            } else {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    public func limits() -> Limits {
        // Fenêtre par fenêtre : une valeur invalide est ignorée, les autres restent.
        guard case .object(let raw)? = Self.read(JSONValue.self, limitsURL) else { return [:] }
        return raw.compactMapValues(LimitRules.window)
    }

    public func updateLimits(_ change: (Limits) -> Limits) throws {
        try locked {
            let before = limits()
            let after = change(before)
            if after != before { try Self.write(after, to: limitsURL) }
        }
    }

    private func path(_ id: String) throws -> URL {
        guard (1...128).contains(id.utf8.count),
              id.utf8.allSatisfy({ $0 == 0x2D || $0 == 0x5F || ($0 | 0x20 >= 0x61 && $0 | 0x20 <= 0x7A) || ($0 >= 0x30 && $0 <= 0x39) })
        else { throw StoreError.invalidSessionID }
        return sessionsDir.appendingPathComponent("\(id).json")
    }

    private func locked(_ body: () throws -> Void) throws {
        let descriptor = open(root.appendingPathComponent(".lock").path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw StoreError.io(errno) }
        defer { close(descriptor) }  // fermer libère le verrou
        var result = flock(descriptor, LOCK_EX)
        while result != 0 && errno == EINTR { result = flock(descriptor, LOCK_EX) }
        guard result == 0 else { throw StoreError.io(errno) }
        try body()
    }

    private static func read<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    /// Écrit puis renomme : un lecteur ne voit jamais un fichier incomplet.
    private static func write<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try write(try encoder.encode(value) + Data("\n".utf8), to: url)
    }

    static func write(_ data: Data, to url: URL, mode: mode_t = 0o600) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent(".tmp-\(UUID().uuidString)")
        do {
            try data.write(to: temporary)
            guard chmod(temporary.path, mode) == 0, rename(temporary.path, url.path) == 0 else {
                throw StoreError.io(errno)
            }
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}
