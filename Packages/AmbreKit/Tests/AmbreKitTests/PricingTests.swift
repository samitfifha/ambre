import Testing
import Foundation
@testable import AmbreKit

private func json(_ s: String) -> JSONValue {
    try! JSONDecoder().decode(JSONValue.self, from: Data(s.utf8))
}

@Test func opusCostFromRealUsage() {
    let usage = json(#"{"input_tokens":2,"output_tokens":129,"cache_read_input_tokens":26252,"cache_creation_input_tokens":19565,"cache_creation":{"ephemeral_1h_input_tokens":19565,"ephemeral_5m_input_tokens":0}}"#)
    let usd = Pricing.usd(model: "claude-opus-5-5", usage: usage)!
    #expect(abs(usd - (2*4 + 129*20 + 26252*0.20 + 19565*8) / 1_000_000) < 1e-9)
}

@Test func cacheCreationWithoutBreakdownUsesFiveMinutePrice() {
    let usage = json(#"{"cache_creation_input_tokens":1000000}"#)
    #expect(abs(Pricing.usd(model: "claude-opus-5-5", usage: usage)! - 5) < 1e-9)
}

@Test func unknownModelUsesFamilyThenOpus() {
    let usage = json(#"{"input_tokens":1000000}"#)
    #expect(Pricing.usd(model: "claude-sonnet-9", usage: usage) == Pricing.usd(model: "claude-sonnet-5-5", usage: usage))
    #expect(Pricing.usd(model: "mystery", usage: usage) == Pricing.usd(model: "claude-opus-5-5", usage: usage))
}

@Test func syntheticModelHasNoCost() {
    #expect(Pricing.usd(model: "<synthetic>", usage: json("{}")) == nil)
}

private let usageText = #"{"input_tokens":10,"output_tokens":20}"#

@Test func entryFromAssistantLine() {
    let line = #"{"type":"assistant","timestamp":"2026-12-17T00:13:59.010Z","cwd":"/x/p/sub","requestId":"req_1","message":{"model":"claude-opus-5-5","usage":\#(usageText)}}"#
    let e = Pricing.entry(line: Data(line.utf8), projectOf: { _ in "/x/p" })!
    #expect(e.r == "req_1")
    #expect(e.project == "/x/p")
    #expect(abs(e.usd - (10*4 + 20*20) / 1_000_000) < 1e-12)
    let expected = ISO8601DateFormatter.withFractions.date(from: "2026-12-17T00:13:59.010Z")!.timeIntervalSince1970
    #expect(e.t == expected)
}

@Test func entryIgnoresLinesWithoutUsageOrRequestId() {
    let noUsage = #"{"timestamp":"2026-12-17T00:13:59.010Z","cwd":"/x","requestId":"r","message":{"model":"claude-opus-5-5"}}"#
    let noRequest = #"{"timestamp":"2026-12-17T00:13:59.010Z","cwd":"/x","message":{"model":"claude-opus-5-5","usage":\#(usageText)}}"#
    let noCwd = #"{"timestamp":"2026-12-17T00:13:59.010Z","requestId":"r","message":{"model":"claude-opus-5-5","usage":\#(usageText)}}"#
    for l in [noUsage, noRequest, noCwd, "pas du json"] {
        #expect(Pricing.entry(line: Data(l.utf8), projectOf: { $0 }) == nil)
    }
}

private extension ISO8601DateFormatter {
    static var withFractions: ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }
}

@Test func projectRootFindsGitParent() throws {
    let fm = FileManager.default
    let temp = fm.temporaryDirectory.appendingPathComponent("projroot-\(UUID().uuidString)").resolvingSymlinksInPath()
    defer { try? fm.removeItem(at: temp) }
    let deep = temp.appendingPathComponent("a/b/c")
    try fm.createDirectory(at: deep, withIntermediateDirectories: true)
    try fm.createDirectory(at: temp.appendingPathComponent("a/.git"), withIntermediateDirectories: true)
    let wt = temp.appendingPathComponent("w/x")
    try fm.createDirectory(at: wt, withIntermediateDirectories: true)
    try Data("gitdir: elsewhere".utf8).write(to: temp.appendingPathComponent("w/.git"))
    let bare = temp.appendingPathComponent("plain")
    try fm.createDirectory(at: bare, withIntermediateDirectories: true)

    let root = ProjectRoot()
    #expect(root.resolve(deep.path) == temp.appendingPathComponent("a").path)
    #expect(root.resolve(wt.path) == temp.appendingPathComponent("w").path)
    #expect(root.resolve(bare.path) == bare.path)
}
