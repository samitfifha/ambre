import Foundation
import Testing
@testable import AmbreKit

private func tempDir() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("feu-\(UUID().uuidString)")
}

private func mode(_ url: URL) -> Int {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? -1
}

private func monthStamp(_ t: Double) -> String {
    let c = Calendar.current.dateComponents([.year, .month], from: Date(timeIntervalSince1970: t))
    return String(format: "%04d-%02d", c.year!, c.month!)
}

@Test func appendCreatesPrivateMonthlyFile() throws {
    let dir = tempDir().appendingPathComponent("historique")
    let t = 1_765_000_000.0  // décembre 2025, heure locale
    try HistoryFiles.append(LimitReading(t: t, limits: ["seven_day": LimitWindow(usedPercentage: 12, resetsAt: t + 9)]), kind: "limites", at: t, in: dir)
    try HistoryFiles.append(LimitReading(t: t + 1, limits: [:]), kind: "limites", at: t + 1, in: dir)
    let file = dir.appendingPathComponent("limites-\(monthStamp(t)).jsonl")
    #expect(mode(dir) == 0o700 && mode(file) == 0o600)
    #expect(HistoryFiles.read(LimitReading.self, kind: "limites", in: dir).map(\.t) == [t, t + 1])
}

@Test func readSkipsGarbageLines() throws {
    let dir = tempDir()
    let t = 1_765_000_000.0
    try HistoryFiles.append(LimitReading(t: t, limits: [:]), kind: "limites", at: t, in: dir)
    let file = dir.appendingPathComponent("limites-\(monthStamp(t)).jsonl")
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd(); try handle.write(contentsOf: Data("{oops\n".utf8)); try handle.close()
    try HistoryFiles.append(LimitReading(t: t + 1, limits: [:]), kind: "limites", at: t + 1, in: dir)
    #expect(HistoryFiles.read(LimitReading.self, kind: "limites", in: dir).map(\.t) == [t, t + 1])
}

@Test func worthRecordingOnlyOnVisibleChange() {
    let a: Limits = ["five_hour": LimitWindow(usedPercentage: 10.2, resetsAt: 100)]
    #expect(!LimitRules.worthRecording(old: a, new: ["five_hour": LimitWindow(usedPercentage: 10.4, resetsAt: 130)]))
    #expect(LimitRules.worthRecording(old: a, new: ["five_hour": LimitWindow(usedPercentage: 11, resetsAt: 100)]))
    #expect(LimitRules.worthRecording(old: a, new: ["five_hour": LimitWindow(usedPercentage: 10, resetsAt: 1000)]))
    #expect(LimitRules.worthRecording(old: a, new: [:]))
    #expect(!LimitRules.worthRecording(old: [:], new: [:]))
}
