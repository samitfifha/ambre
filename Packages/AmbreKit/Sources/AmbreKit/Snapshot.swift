import Foundation

public struct Snapshot: Equatable, Sendable {
    public enum Action: Equatable, Sendable { case open, resume }

    public struct Row: Identifiable, Equatable, Sendable {
        public var id, project: String
        public var state: SessionStatus
        public var detail, lastPrompt, git: String
        public var action: Action
        public var tool: Tool?

        public init(id: String, project: String, state: SessionStatus, detail: String,
                    lastPrompt: String, git: String, action: Action, tool: Tool? = nil) {
            self.id = id; self.project = project; self.state = state; self.detail = detail
            self.lastPrompt = lastPrompt; self.git = git; self.action = action; self.tool = tool
        }
    }

    public struct Gauge: Equatable, Sendable {
        public var label: String
        public var usedPercentage: Int
        public var resetsAt: Date

        public init(label: String, usedPercentage: Int, resetsAt: Date) {
            self.label = label; self.usedPercentage = usedPercentage; self.resetsAt = resetsAt
        }
    }

    public var state: SessionStatus
    public var waiting: Int
    public var rows: [Row]
    public var limits: [Gauge]

    public init(state: SessionStatus, waiting: Int, rows: [Row], limits: [Gauge]) {
        self.state = state; self.waiting = waiting; self.rows = rows; self.limits = limits
    }

    public static let empty = Snapshot(state: .done, waiting: 0, rows: [], limits: [])
}

public enum SnapshotBuilder {
    public static let maxResumable = 5
    public static let retention = 14.0 * 86_400
    private static let day = 86_400.0
    private static let priority: [SessionStatus] = [.waiting, .error, .working, .done]
    private static let limitLabels = [("five_hour", "5 h"), ("seven_day", "semaine")]

    public static func isEnded(_ session: Session, alive: Set<String>) -> Bool {
        session.ended || !alive.contains(session.id)
    }

    public static func isExpired(_ session: Session, alive: Set<String>, now: Double) -> Bool {
        isEnded(session, alive: alive) && now - session.updatedAt > retention
    }

    public static func build(sessions: [Session], limits: Limits, alive: Set<String>, now: Double) -> Snapshot {
        // Tris stables comme en Python : l'indice départage les égalités.
        let recentFirst = sessions.enumerated()
            .sorted { ($0.element.updatedAt, $1.offset) > ($1.element.updatedAt, $0.offset) }.map(\.element)
        let opened = recentFirst.filter { !isEnded($0, alive: alive) }.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
        let openCwds = Set(opened.map(\.cwd))
        var seen = Set<String>()
        let resumable = recentFirst.filter {
            isEnded($0, alive: alive) && !$0.lastPrompt.isEmpty && !openCwds.contains($0.cwd) && seen.insert($0.cwd).inserted
        }
        let states = opened.map(SessionRules.displayState)
        return Snapshot(
            state: states.first ?? .done,
            waiting: states.filter { $0 == .waiting }.count,
            rows: opened.map { row($0, ended: false, now: now) }
                + resumable.prefix(maxResumable).map { row($0, ended: true, now: now) },
            limits: limitLabels.compactMap { name, label in
                guard let window = limits[name], window.resetsAt > now else { return nil }
                return Snapshot.Gauge(
                    label: label, usedPercentage: window.usedPercentage.isNaN ? 0 : Int(min(max(window.usedPercentage.rounded(.toNearestOrEven), 0), 100)),
                    resetsAt: Date(timeIntervalSince1970: window.resetsAt))
            })
    }

    public static func formatAge(_ seconds: Double) -> String {
        if seconds < 60 { return "à l'instant" }
        if seconds < 3_600 { return "il y a \(Int(seconds / 60)) min" }
        if seconds < day { return "il y a \(Int(seconds / 3_600)) h" }
        return "il y a \(Int(seconds / day)) j"
    }

    private static func rank(_ session: Session) -> Int {
        priority.firstIndex(of: SessionRules.displayState(session))!
    }

    private static func row(_ session: Session, ended: Bool, now: Double) -> Snapshot.Row {
        let state = ended ? SessionStatus.done : SessionRules.displayState(session)
        var detail = ended ? "fermée" : SessionRules.displayDetail(session)
        if state == .done { detail += " " + formatAge(now - session.updatedAt) }
        return Snapshot.Row(
            id: session.id, project: SessionRules.projectName(session.cwd), state: state, detail: detail,
            lastPrompt: session.lastPrompt, git: gitText(session), action: ended ? .resume : .open,
            tool: session.tool)
    }

    private static func gitText(_ session: Session) -> String {
        let changed = session.changedFiles ?? 0
        var parts = session.branch.flatMap { $0.isEmpty ? nil : [$0] } ?? []
        if changed != 0 { parts.append(changed == 1 ? "1 fichier modifié" : "\(changed) fichiers modifiés") }
        return parts.joined(separator: " · ")
    }
}
