import Foundation

/// Lit les conversations `~/.claude/projects/**/*.jsonl` en reprenant où la passe précédente s'était arrêtée.
public enum CostCollector {
    private struct State: Codable { var offsets: [String: UInt64] = [:] }

    private static let usageNeedle = Data(#""usage""#.utf8)
    private static let chunkSize = 1 << 20

    /// Renvoie le nombre de coûts ajoutés.
    public static func collect(projectsDir: URL, historyDir: URL) throws -> Int {
        let fm = FileManager.default
        try fm.createDirectory(at: historyDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let stateURL = historyDir.appendingPathComponent("couts.state")
        var state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: stateURL))) ?? State()

        // Dossier illisible : on garde les positions, sinon la passe suivante relirait tout.
        guard (try? fm.contentsOfDirectory(atPath: projectsDir.path)) != nil,
              let walker = fm.enumerator(at: projectsDir, includingPropertiesForKeys: nil) else { return 0 }
        var files: [URL] = []
        for case let url as URL in walker where url.pathExtension == "jsonl" { files.append(url) }

        let roots = ProjectRoot()  // non Sendable : un par passe
        var seen = Set<String>()
        var added = 0
        var offsets: [String: UInt64] = [:]  // nil (jamais lu) : pas d'entrée
        for url in files {
            let before = state.offsets[url.path]
            // Une erreur sur un fichier garde son ancienne position : rien n'est perdu, les autres fichiers continuent.
            do {
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let size = try handle.seekToEnd()
                var position = before ?? 0
                if position > size { position = 0 }
                try handle.seek(toOffset: position)

                var carry = Data()
                while let chunk = try handle.read(upToCount: chunkSize), !chunk.isEmpty {
                    carry.append(chunk)
                    guard let last = carry.lastIndex(of: UInt8(ascii: "\n")) else { continue }
                    let buffer = carry
                    carry = Data(buffer[(last + 1)...])
                    position += UInt64(last + 1)
                    for line in buffer[..<last].split(separator: UInt8(ascii: "\n")) {
                        let line = Data(line)
                        guard line.range(of: usageNeedle) != nil,
                              let entry = Pricing.entry(line: line, projectOf: roots.resolve),
                              seen.insert(entry.r).inserted else { continue }
                        try HistoryFiles.append(entry, kind: "couts", at: entry.t, in: historyDir)
                        added += 1
                    }
                }
                offsets[url.path] = position
            } catch {
                offsets[url.path] = before
            }
        }
        state.offsets = offsets  // retire aussi les chemins disparus
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        try Store.write(try encoder.encode(state), to: stateURL)
        return added
    }
}
