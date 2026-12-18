import Foundation
import Testing
@testable import AmbreKit

struct SystemTests {
    @Test func parseBranch() {
        #expect(SystemProbe.parseBranch("## feat/v1.2...origin/x [ahead 1]") == "feat/v1.2")
        #expect(SystemProbe.parseBranch("## No commits yet on main") == "main")
        #expect(SystemProbe.parseBranch("## HEAD (no branch)") == nil)
    }

    @Test func outsideRepository() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(SystemProbe.gitSummary(cwd: folder.path) == nil)
        #expect(SystemProbe.gitSummary(cwd: folder.path, git: nil) == nil)
    }

    @Test func gitIsSkippedWithoutDeveloperTools() throws {
        #expect(SystemProbe.gitExecutable(path: "/usr/bin", developerToolsInstalled: { false }) == nil)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let fake = folder.appendingPathComponent("git")
        try "#!/bin/sh\n".write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        #expect(SystemProbe.gitExecutable(path: "\(folder.path):/usr/bin", developerToolsInstalled: { false })?.path == fake.path)
    }

    @Test func claudeProcessSkipsShellsAndAliveRules() {
        let facts = SystemProbe.claudeProcess()
        #expect(facts != nil)
        var session = Session.new(id: "a", cwd: "/")
        #expect(SystemProbe.aliveSessions([session]) == ["a"])
        if let facts {
            session.pid = facts.pid; session.started = facts.started
            #expect(SystemProbe.aliveSessions([session]) == ["a"])
            session.started = "x"
            #expect(SystemProbe.aliveSessions([session]).isEmpty)
        }
    }

    @Test func parsesPsLine() throws {
        let (pid, entry) = try #require(SystemProbe.parseProcess("  12   1 ttys003 Mon Dec 17 10:00:00 2026 -/bin/zsh"))
        #expect(pid == 12 && entry.parent == 1 && entry.tty == "/dev/ttys003")
        #expect(entry.started == "Mon Dec 17 10:00:00 2026" && entry.name == "zsh")
    }

    @Test func repositoryConfigCannotRunCommands() throws {
        guard let git = SystemProbe.gitExecutable() else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let marker = folder.appendingPathComponent("marker").path
        let script = folder.appendingPathComponent("hook.sh")
        try "#!/bin/sh\ntouch '\(marker)'\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        let repo = folder.appendingPathComponent("repo").path
        try FileManager.default.createDirectory(atPath: repo, withIntermediateDirectories: true)
        #expect(runProcess(git, ["init", "-q", repo])?.status == 0)
        #expect(runProcess(git, ["-C", repo, "config", "core.fsmonitor", script.path])?.status == 0)
        #expect(SystemProbe.gitSummary(cwd: repo, git: git) != nil)
        #expect(!FileManager.default.fileExists(atPath: marker))
    }
}
