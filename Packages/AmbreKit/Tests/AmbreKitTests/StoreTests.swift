import Foundation
import Testing
@testable import AmbreKit

private func tempStore() throws -> (Store, URL) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("feu-\(UUID().uuidString)")
    return (try Store(root: root), root)
}

private func mode(_ url: URL) -> Int {
    (try? FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int) ?? -1
}

@Test func filesArePrivate() throws {
    let (store, root) = try tempStore()
    try store.updateSession("s1") { _ in Session.new(id: "s1", cwd: "/p") }
    try store.updateLimits { _ in ["five_hour": LimitWindow(usedPercentage: 1, resetsAt: 2)] }
    #expect(mode(root) == 0o700)
    #expect(mode(root.appendingPathComponent("sessions/s1.json")) == 0o600)
    #expect(mode(root.appendingPathComponent("sessions/limits.state")) == 0o600)
    #expect(mode(root.appendingPathComponent(".lock")) == 0o600)
    #expect(store.configURL.lastPathComponent == "config.json")
}

@Test func concurrentUpdatesLoseNothing() throws {
    let (store, _) = try tempStore()
    DispatchQueue.concurrentPerform(iterations: 12) { i in
        try! store.updateSession("s") { old in
            var s = old ?? Session.new(id: "s", cwd: "/p")
            s.pending.append(PendingItem(agent: "", key: "k\(i)", detail: "d"))
            return s
        }
    }
    #expect(try store.session("s")?.pending.count == 12)
    #expect(store.sessions().count == 1)
}

@Test func nilRemovesSession() throws {
    let (store, _) = try tempStore()
    try store.updateSession("s") { _ in Session.new(id: "s", cwd: "/p") }
    try store.updateSession("s") { _ in nil }
    #expect(try store.session("s") == nil)
}

@Test func invalidIDIsRejected() throws {
    let (store, _) = try tempStore()
    #expect(throws: StoreError.invalidSessionID) { try store.session("../../x") }
}

@Test func undecodableFilesAreSkipped() throws {
    let (store, root) = try tempStore()
    try "{nope".write(to: root.appendingPathComponent("sessions/bad.json"), atomically: true, encoding: .utf8)
    #expect(store.sessions().isEmpty)
}

@Test func limitsAreDecodedPerWindow() throws {
    let (store, root) = try tempStore()
    let json = #"{"five_hour": {"used_percentage": 5, "resets_at": 9}, "seven_day": null}"#
    try json.write(to: root.appendingPathComponent("sessions/limits.state"), atomically: true, encoding: .utf8)
    #expect(store.limits() == ["five_hour": LimitWindow(usedPercentage: 5, resetsAt: 9)])
}

@Test func oldFolderIsAdopted() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("feu-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let old = home.appendingPathComponent(".claude-feu/sessions")
    try FileManager.default.createDirectory(at: old, withIntermediateDirectories: true)
    try Data("{}".utf8).write(to: old.appendingPathComponent("s1.json"))
    let root = Store.adoptOldFolder(home: home)
    #expect(root.path == home.appendingPathComponent(".ambre").path)
    #expect(FileManager.default.fileExists(atPath: root.appendingPathComponent("sessions/s1.json").path))
    #expect(!FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude-feu").path))
}

@Test func newFolderIsNeverReplaced() throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("feu-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    for name in [".claude-feu", ".ambre"] {
        try FileManager.default.createDirectory(at: home.appendingPathComponent(name), withIntermediateDirectories: true)
        try Data(name.utf8).write(to: home.appendingPathComponent("\(name)/marque"))
    }
    let root = Store.adoptOldFolder(home: home)
    #expect(try String(contentsOf: root.appendingPathComponent("marque"), encoding: .utf8) == ".ambre")
    #expect(FileManager.default.fileExists(atPath: home.appendingPathComponent(".claude-feu/marque").path))
}
