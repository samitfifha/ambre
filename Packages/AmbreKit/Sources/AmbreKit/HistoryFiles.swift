import Foundation

/// Un relevé des limites, écrit par le hook quand quelque chose change.
public struct LimitReading: Codable, Equatable, Sendable {
    public var t: Double
    public var limits: Limits

    public init(t: Double, limits: Limits) { self.t = t; self.limits = limits }
}

/// Fichiers JSONL mensuels `<kind>-AAAA-MM.jsonl` (kind : « limites » ou « couts »).
public enum HistoryFiles {
    static func fileURL(kind: String, at t: Double, in dir: URL) -> URL {
        let c = Calendar.current.dateComponents([.year, .month], from: Date(timeIntervalSince1970: t))
        return dir.appendingPathComponent(String(format: "%@-%04d-%02d.jsonl", kind, c.year!, c.month!))
    }

    static func append<T: Encodable>(_ value: T, kind: String, at t: Double, in dir: URL) throws {
        try FileManager.default.createDirectory(
            at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let line = try encoder.encode(value) + Data("\n".utf8)
        let file = fileURL(kind: kind, at: t, in: dir)
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_APPEND | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw StoreError.io(errno) }
        defer { close(descriptor) }
        // Un seul write : les lignes de deux écrivains ne se mélangent pas.
        guard line.withUnsafeBytes({ write(descriptor, $0.baseAddress, $0.count) }) == line.count else {
            throw StoreError.io(errno)
        }
    }

    public static func read<T: Decodable>(_ type: T.Type, kind: String, in dir: URL) -> [T] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? [])
            .filter { $0.hasPrefix("\(kind)-") && $0.hasSuffix(".jsonl") }.sorted()
        let decoder = JSONDecoder()
        return names.flatMap { name -> [T] in
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)) else { return [] }
            return data.split(separator: UInt8(ascii: "\n")).compactMap { try? decoder.decode(type, from: $0) }
        }
    }
}
