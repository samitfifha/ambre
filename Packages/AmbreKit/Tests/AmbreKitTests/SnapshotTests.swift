import Foundation
import Testing
@testable import AmbreKit

private let now = 100.0 * 86_400

private func make(_ id: String, _ cwd: String, status: SessionStatus = .done, pending: [PendingItem] = [],
                  ended: Bool = false, updatedAt: Double = now, branch: String? = nil,
                  changedFiles: Int? = nil) -> Session {
    var s = Session.new(id: id, cwd: cwd)
    s.status = status; s.pending = pending; s.ended = ended; s.updatedAt = updatedAt
    s.lastPrompt = "x"; s.branch = branch; s.changedFiles = changedFiles
    return s
}

@Test func orderStateAndActions() {
    let pending = [PendingItem(agent: "", key: "k", detail: "attend ton accord")]
    let sessions = [make("done", "/p/a"), make("run", "/p/b", status: .working),
                    make("wait", "/p/c", pending: pending), make("old", "/p/d", ended: true)]
    let view = SnapshotBuilder.build(sessions: sessions, limits: [:], alive: ["done", "run", "wait"], now: now)
    #expect(view.state == .waiting)
    #expect(view.waiting == 1)
    #expect(view.rows.map(\.id) == ["wait", "run", "done", "old"])
    #expect(view.rows.map(\.action) == [.open, .open, .open, .resume])
}

@Test func killedTerminalBecomesResumable() {
    let view = SnapshotBuilder.build(sessions: [make("s", "/p", status: .working)], limits: [:], alive: [], now: now)
    #expect(view.state == .done)
    #expect(view.rows[0].action == .resume)
}

@Test func oneResumablePerProject() {
    let sessions = [make("new", "/p", ended: true), make("old", "/p", ended: true, updatedAt: now - 9),
                    make("closed", "/q", ended: true), make("open", "/q")]
    let rows = SnapshotBuilder.build(sessions: sessions, limits: [:], alive: ["open"], now: now).rows
    #expect(rows.map(\.id) == ["open", "new"])
}

@Test func gitTextLimitsAndAge() {
    let limits: Limits = ["five_hour": LimitWindow(usedPercentage: 50.6, resetsAt: now + 1),
                          "seven_day": LimitWindow(usedPercentage: 23, resetsAt: now - 1)]
    let view = SnapshotBuilder.build(sessions: [make("s", "/p", branch: "main", changedFiles: 2)],
                                     limits: limits, alive: ["s"], now: now)
    #expect(view.rows[0].git == "main · 2 fichiers modifiés")
    #expect(view.limits == [Snapshot.Gauge(label: "5 h", usedPercentage: 51, resetsAt: Date(timeIntervalSince1970: now + 1))])
    #expect(SnapshotBuilder.formatAge(720) == "il y a 12 min")
}

@Test func expiry() {
    #expect(SnapshotBuilder.isExpired(make("s", "/p", updatedAt: now - SnapshotBuilder.retention - 1), alive: [], now: now))
    #expect(!SnapshotBuilder.isExpired(make("s", "/p", updatedAt: 0), alive: ["s"], now: now))
}

@Test func hugeOrNonFinitePercentageDoesNotTrap() {
    for value in [1e30, -1e30, Double.infinity, Double.nan] {
        let limits: Limits = ["five_hour": LimitWindow(usedPercentage: value, resetsAt: now + 1)]
        let view = SnapshotBuilder.build(sessions: [], limits: limits, alive: [], now: now)
        #expect((0...100).contains(view.limits[0].usedPercentage))
    }
}

@Test func rowCarriesTool() {
    var codex = make("c", "/p/c"); codex.tool = .codex
    let view = SnapshotBuilder.build(sessions: [codex, make("k", "/p/k")], limits: [:], alive: ["c", "k"], now: now)
    #expect(Dictionary(uniqueKeysWithValues: view.rows.map { ($0.id, $0.tool) }) == ["c": .codex, "k": nil])
}
