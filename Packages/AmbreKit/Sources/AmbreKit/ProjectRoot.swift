import Foundation

/// Trouve le dossier racine d'un projet (premier parent avec `.git`). Un seul propriétaire à la fois.
public final class ProjectRoot {
    private var cache: [String: String] = [:]

    public init() {}

    public func resolve(_ cwd: String) -> String {
        if let hit = cache[cwd] { return hit }
        var dir = URL(fileURLWithPath: cwd)
        var root = cwd
        while true {
            if FileManager.default.fileExists(atPath: dir.appendingPathComponent(".git").path) {
                root = dir.path
                break
            }
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path { break }
            dir = parent
        }
        cache[cwd] = root
        return root
    }
}
