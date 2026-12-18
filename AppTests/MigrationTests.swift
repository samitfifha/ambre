import Foundation
import Testing

struct MigrationTests {
    private func makeHome() throws -> URL {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("claude-feu-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private func paths(_ home: URL, bundlePath: String = "/Applications/Ambre.app") -> Connection.Paths {
        // Jamais le vrai /Applications : la migration y supprime l'ancienne app.
        Connection.Paths(home: home, storeRoot: home.appendingPathComponent("store"),
                         settingsURL: home.appendingPathComponent("settings.json"), bundlePath: bundlePath,
                         systemApplications: home.appendingPathComponent("Systeme"))
    }

    private func makeApp(at url: URL, identifier: String) throws {
        let contents = url.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try (["CFBundleIdentifier": identifier] as NSDictionary).write(to: contents.appendingPathComponent("Info.plist"))
    }

    // quitOld vide : le test ne doit jamais quitter le vrai prototype du Mac.
    @Test func removesEngineAndPrototypeApp() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let p = paths(home)
        try FileManager.default.createDirectory(at: p.prototypeEngine, withIntermediateDirectories: true)
        try makeApp(at: p.prototypeApp, identifier: Connection.prototypeIdentifier)
        #expect(try Connection.migrate(p, quitOld: {}))
        #expect(!FileManager.default.fileExists(atPath: p.prototypeEngine.path))
        #expect(!FileManager.default.fileExists(atPath: p.prototypeApp.path))
        #expect(try !Connection.migrate(p, quitOld: {})) // rien à faire la seconde fois
    }

    @Test func keepsAppWithAnotherIdentifier() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let p = paths(home)
        try makeApp(at: p.prototypeApp, identifier: "com.exemple.autre")
        #expect(try !Connection.migrate(p, quitOld: {}))
        #expect(FileManager.default.fileExists(atPath: p.prototypeApp.path))
    }

    @Test func neverRemovesTheRunningApp() throws {
        let home = try makeHome()
        defer { try? FileManager.default.removeItem(at: home) }
        let p = paths(home, bundlePath: home.appendingPathComponent("Applications/Claude Feu.app").path)
        try makeApp(at: p.prototypeApp, identifier: Connection.prototypeIdentifier)
        #expect(try !Connection.migrate(p, quitOld: {}))
        #expect(FileManager.default.fileExists(atPath: p.prototypeApp.path))
    }

    @Test func brokenOtherToolDoesNotBlockClaude() throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let p = paths(home)
        let gemini = home.appendingPathComponent(".gemini/settings.json")
        try FileManager.default.createDirectory(at: gemini.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{ // commentaire".utf8).write(to: gemini)
        let problems = try Connection.eachTool(p) { _ = try $0.install(hook: p.hook, claudeVersion: nil) }
        #expect(problems.count == 1 && problems[0].hasPrefix("Gemini : "))
        #expect(try String(contentsOf: p.settingsURL, encoding: .utf8).contains("ambre-hook"))
        #expect(try String(contentsOf: gemini, encoding: .utf8) == "{ // commentaire")
    }

    @Test func removesAppWithTheOldName() throws {
        let home = try makeHome(); defer { try? FileManager.default.removeItem(at: home) }
        let p = paths(home, bundlePath: home.appendingPathComponent("Applications/Ambre.app").path)
        let old = p.systemApplications.appendingPathComponent("Claude Feu.app")
        try makeApp(at: old, identifier: Connection.oldIdentifier)
        var quit = false
        #expect(try Connection.migrate(p, quitOld: { quit = true }))
        #expect(quit && !FileManager.default.fileExists(atPath: old.path))
    }
}
