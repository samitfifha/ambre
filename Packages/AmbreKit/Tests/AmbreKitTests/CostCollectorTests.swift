import Testing
import Foundation
@testable import AmbreKit

private func tempDir() -> URL {
    let d = FileManager.default.temporaryDirectory.appendingPathComponent("collector-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
    return d
}

private func assistant(_ id: String, pad: Int = 0) -> String {
    #"{"pad":"\#(String(repeating: "x", count: pad))","type":"assistant","timestamp":"2026-12-17T00:13:59.010Z","cwd":"/nonexistent/p","requestId":"\#(id)","message":{"model":"claude-opus-5-5","usage":{"input_tokens":10,"output_tokens":20}}}"# + "\n"
}

private func put(_ text: String, at url: URL) {
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data(text.utf8).write(to: url)
}

private func append(_ text: String, to url: URL) {
    let h = try! FileHandle(forWritingTo: url)
    try! h.seekToEnd()
    try! h.write(contentsOf: Data(text.utf8))
    try! h.close()
}

private struct Setup {
    let projects = tempDir()
    let history = tempDir()
    var file: URL { projects.appendingPathComponent("p/s.jsonl") }
    func collect() throws -> Int { try CostCollector.collect(projectsDir: projects, historyDir: history) }
    func stored() -> [CostEntry] { HistoryFiles.read(CostEntry.self, kind: "couts", in: history) }
}

@Test func collectorReadsNewLinesOnly() throws {
    let s = Setup()
    put(assistant("a") + assistant("b"), at: s.file)
    #expect(try s.collect() == 2)
    append(assistant("c"), to: s.file)
    #expect(try s.collect() == 1)
    #expect(try s.collect() == 0)
    #expect(s.stored().count == 3)
}

@Test func collectorResumesAfterPartialLine() throws {
    let s = Setup()
    let line = assistant("a")
    put(String(line.dropLast()), at: s.file)
    #expect(try s.collect() == 0)
    append("\n", to: s.file)
    #expect(try s.collect() == 1)
}

@Test func collectorRestartsShrunkFile() throws {
    let s = Setup()
    put(assistant("a") + assistant("b") + assistant("c"), at: s.file)
    #expect(try s.collect() == 3)
    put(assistant("d") + assistant("e"), at: s.file)
    #expect(try s.collect() == 2)
}

@Test func collectorSkipsLinesWithoutUsage() throws {
    let s = Setup()
    let user = #"{"type":"user","message":{"content":"\#(String(repeating: "x", count: 3_000_000))"}}"# + "\n"
    put(user + assistant("a"), at: s.file)
    #expect(try s.collect() == 1)
}

@Test func collectorReadsLargeFileInChunks() throws {
    let s = Setup()
    let text = (0..<5000).map { assistant("r\($0)", pad: 400) }.joined()
    #expect(text.utf8.count > 2_000_000)  // franchit au moins deux limites de bloc
    put(text, at: s.file)
    #expect(try s.collect() == 5000)
    #expect(s.stored().count == 5000)
}

@Test func collectorIncludesSubagents() throws {
    let s = Setup()
    put(assistant("a"), at: s.projects.appendingPathComponent("p/s/subagents/agent-x.jsonl"))
    #expect(try s.collect() == 1)
}

@Test func collectorDedupesWithinRun() throws {
    let s = Setup()
    put(assistant("a") + assistant("a") + assistant("a"), at: s.file)
    #expect(try s.collect() == 1)
}

@Test func collectorSurvivesUnreadableFile() throws {
    let s = Setup()
    put(assistant("a"), at: s.file)
    try FileManager.default.createDirectory(at: s.projects.appendingPathComponent("p/bad.jsonl"), withIntermediateDirectories: true)
    #expect(try s.collect() == 1)
    #expect(try s.collect() == 0)
    #expect(s.stored().count == 1)
}

@Test func collectorKeepsOffsetsWhenProjectsDirIsUnreadable() throws {
    let s = Setup()
    put(assistant("a") + assistant("b"), at: s.file)
    #expect(try s.collect() == 2)
    let moved = s.projects.deletingLastPathComponent().appendingPathComponent("away-\(UUID().uuidString)")
    try FileManager.default.moveItem(at: s.projects, to: moved)
    #expect(try s.collect() == 0)
    try FileManager.default.moveItem(at: moved, to: s.projects)
    #expect(try s.collect() == 0)
    #expect(s.stored().count == 2)
}
