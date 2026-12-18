import Foundation
import Testing
@testable import AmbreKit

struct TerminalTests {
    @Test func resumeQuotesEverything() throws {
        let cwd = "/p/l'app \"x\"; rm -rf ~"
        let session = Session.new(id: "s1", cwd: cwd)
        let shell = try #require(try TerminalCommand.make(for: session, ended: true).last)
        let probe = String(shell.components(separatedBy: " && ")[0].replacingOccurrences(of: "cd ", with: "printf %s ", options: [], range: shell.range(of: "cd ")))
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", probe]
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(String(decoding: data, as: UTF8.self) == cwd)
    }

    @Test func focus() throws {
        var base = Session.new(id: "s", cwd: "/p")
        base.tty = "/dev/ttys001"
        for bundle in [TerminalCommand.terminal, TerminalCommand.iterm] {
            base.bundleId = bundle
            let command = try TerminalCommand.make(for: base, ended: false)
            #expect(command.first == "/usr/bin/osascript")
            #expect(command.last == "/dev/ttys001")
        }
        base.bundleId = "dev.zed.Zed"
        #expect(try TerminalCommand.make(for: base, ended: false) == ["/usr/bin/open", "-b", "dev.zed.Zed", "/p"])
        base.bundleId = nil
        #expect(throws: TerminalError.unknownApplication) { try TerminalCommand.make(for: base, ended: false) }
        #expect(TerminalError.unknownApplication.localizedDescription == "Je ne sais pas dans quelle application tourne cette session.")
    }

    @Test func shellQuoteMatchesShlex() {
        #expect(TerminalCommand.shellQuote("") == "''")
        #expect(TerminalCommand.shellQuote("a/b-c.d") == "a/b-c.d")
        #expect(TerminalCommand.shellQuote("a b") == "'a b'")
        #expect(TerminalCommand.shellQuote("it's") == "'it'\"'\"'s'")
    }
}

@Test func resumeIsClaudeOnly() {
    var session = Session.new(id: "g", cwd: "/p"); session.tool = .gemini
    #expect(throws: TerminalError.self) { try TerminalCommand.make(for: session, ended: true) }
}
