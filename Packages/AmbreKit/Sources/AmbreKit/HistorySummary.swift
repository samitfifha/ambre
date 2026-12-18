import Foundation

public struct ProjectShare: Equatable, Sendable {
    public var project: String
    public var name: String
    public var costUSD: Double
    public var share: Double?  // en points de %

    public init(project: String, name: String, costUSD: Double, share: Double?) {
        self.project = project; self.name = name; self.costUSD = costUSD; self.share = share
    }
}

public struct WindowSummary: Equatable, Sendable {
    public var start: Date
    public var end: Date
    public var usedPercentage: Double

    public init(start: Date, end: Date, usedPercentage: Double) {
        self.start = start; self.end = end; self.usedPercentage = usedPercentage
    }
}

/// L'usage d'un jour du calendrier (ou de sa part dans une semaine, si la remise à zéro le coupe).
public struct DayUsage: Codable, Equatable, Sendable {
    public var day: Date  // début du jour, heure locale
    public var costUSD: Double
    public var share: Double?  // points du % hebdo, nil si le % de la semaine est inconnu

    public init(day: Date, costUSD: Double, share: Double?) {
        self.day = day; self.costUSD = costUSD; self.share = share
    }
}

public struct WeekSummary: Equatable, Sendable, Identifiable {
    public var id: Date { start }
    public var start: Date
    public var end: Date
    public var isCurrent: Bool
    public var usedPercentage: Double?  // nil = « % inconnu »
    public var projects: [ProjectShare]  // triés par part, puis coût, décroissants
    public var fiveHour: [WindowSummary]  // par date
    public var totalCostUSD: Double
    public var days: [DayUsage]  // par date, seulement les jours avec un coût

    public init(start: Date, end: Date, isCurrent: Bool, usedPercentage: Double?,
                projects: [ProjectShare], fiveHour: [WindowSummary], totalCostUSD: Double, days: [DayUsage] = []) {
        self.start = start; self.end = end; self.isCurrent = isCurrent; self.usedPercentage = usedPercentage
        self.projects = projects; self.fiveHour = fiveHour; self.totalCostUSD = totalCostUSD; self.days = days
    }
}

public struct ProjectSummary: Equatable, Sendable, Identifiable {
    public var id: String { project }
    public var project: String
    public var name: String
    public var recentCostUSD: Double
    public var recentShare: Double?  // nil : aucun % connu ; 4 dernières semaines, en cours comprise
    public var totalCostUSD: Double
    public var totalShare: Double?  // somme des parts des semaines au % connu

    public init(project: String, name: String, recentCostUSD: Double, recentShare: Double?,
                totalCostUSD: Double, totalShare: Double?) {
        self.project = project; self.name = name; self.recentCostUSD = recentCostUSD
        self.recentShare = recentShare; self.totalCostUSD = totalCostUSD; self.totalShare = totalShare
    }
}

public enum HistorySummary {
    static let weekLength = 7 * 86_400.0

    /// Plus récente d'abord.
    public static func weeks(readings: [LimitReading], costs: [CostEntry], now: Date, calendar: Calendar = .current) -> [WeekSummary] {
        let nowT = now.timeIntervalSince1970
        var seen = Set<String>()
        let costs = costs.filter { seen.insert($0.r).inserted }
        let oldestCost = costs.map(\.t).min()

        // Semaines (début, fin, %) de la plus ancienne à la plus récente.
        var spans: [(start: Double, end: Double, pct: Double?)] = []
        let known = windows("seven_day", in: readings)
        if known.isEmpty {
            guard let oldestCost else { return [] }
            let day = calendar.startOfDay(for: Date(timeIntervalSince1970: oldestCost))
            let weekday = calendar.component(.weekday, from: day)  // 1 = dimanche
            var start = calendar.date(byAdding: .day, value: -((weekday + 5) % 7), to: day)!
            repeat {
                let end = calendar.date(byAdding: .day, value: 7, to: start)!
                spans.append((start.timeIntervalSince1970, end.timeIntervalSince1970, nil))
                start = end
            } while start <= now
        } else {
            for (end, pct) in known {
                var start = end - weekLength
                if let last = spans.last {
                    // Si l'heure de remise a bougé, les semaines se chevauchent : un coût ne compte qu'une fois.
                    start = max(start, last.end)
                    var gap = last.end
                    while start - gap > LimitRules.sameWindowTolerance {
                        spans.append((gap, min(gap + weekLength, start), nil))
                        gap += weekLength
                    }
                }
                spans.append((start, end, pct))
            }
            while spans.last!.end <= nowT {
                let end = spans.last!.end
                spans.append((end, end + weekLength, nil))
            }
            if let oldestCost {
                while spans[0].start > oldestCost {
                    spans.insert((spans[0].start - weekLength, spans[0].start, nil), at: 0)
                }
            }
        }

        let fiveHour = windows("five_hour", in: readings)
        let names = displayNames(Array(Set(costs.map(\.project))))
        return spans.reversed().map { span in
            let inWeek = costs.filter { $0.t >= span.start && $0.t < span.end }
            let total = inWeek.reduce(0) { $0 + $1.usd }
            let byProject = Dictionary(grouping: inWeek, by: \.project).mapValues { $0.reduce(0) { $0 + $1.usd } }
            let projects = byProject.map { project, cost in
                ProjectShare(project: project, name: names[project] ?? project, costUSD: cost,
                             share: span.pct.flatMap { total > 0 ? $0 * cost / total : nil })
            }.sorted { ($0.share ?? 0, $0.costUSD, $1.project) > ($1.share ?? 0, $1.costUSD, $0.project) }
            // Même partage que les projets : le % de la semaine au prorata du coût.
            let byDay = Dictionary(grouping: inWeek) { calendar.startOfDay(for: Date(timeIntervalSince1970: $0.t)) }
            let days = byDay.map { day, entries in
                let cost = entries.reduce(0) { $0 + $1.usd }
                return DayUsage(day: day, costUSD: cost, share: span.pct.flatMap { total > 0 ? $0 * cost / total : nil })
            }.sorted { $0.day < $1.day }
            return WeekSummary(
                start: Date(timeIntervalSince1970: span.start), end: Date(timeIntervalSince1970: span.end),
                isCurrent: span.end > nowT, usedPercentage: span.pct, projects: projects,
                fiveHour: fiveHour.compactMap { end, pct in
                    let start = end - 5 * 3600
                    guard start >= span.start && start < span.end else { return nil }
                    return WindowSummary(start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end), usedPercentage: pct)
                },
                totalCostUSD: total, days: days)
        }
    }

    /// Triés par part totale, puis coût total, décroissants.
    public static func projects(_ weeks: [WeekSummary]) -> [ProjectSummary] {
        var summaries: [String: ProjectSummary] = [:]
        for (index, week) in weeks.enumerated() {
            for p in week.projects {
                var s = summaries[p.project] ?? ProjectSummary(project: p.project, name: p.name, recentCostUSD: 0, recentShare: nil, totalCostUSD: 0, totalShare: nil)
                s.totalCostUSD += p.costUSD
                if let share = p.share { s.totalShare = (s.totalShare ?? 0) + share }
                if index < 4 {  // `weeks` est trié du plus récent au plus ancien
                    s.recentCostUSD += p.costUSD
                    if let share = p.share { s.recentShare = (s.recentShare ?? 0) + share }
                }
                summaries[p.project] = s
            }
        }
        // part inconnue (nil) après les parts connues
        return summaries.values.sorted { ($0.totalShare ?? -1, $0.totalCostUSD, $1.project) > ($1.totalShare ?? -1, $1.totalCostUSD, $0.project) }
    }

    public static func load(historyDir: URL, now: Date = .now) -> (weeks: [WeekSummary], projects: [ProjectSummary]) {
        let weeks = weeks(readings: HistoryFiles.read(LimitReading.self, kind: "limites", in: historyDir),
                          costs: HistoryFiles.read(CostEntry.self, kind: "couts", in: historyDir), now: now)
        return (weeks, projects(weeks))
    }

    /// Dernier composant du chemin ; en cas de doublon `parent/dernier`, puis le chemin complet.
    static func displayNames(_ paths: [String]) -> [String: String] {
        let levels: [(String) -> String] = [
            { ($0 as NSString).lastPathComponent },
            { (($0 as NSString).deletingLastPathComponent as NSString).lastPathComponent + "/" + ($0 as NSString).lastPathComponent },
        ]
        let paths = Set(paths)
        var result: [String: String] = [:]
        for path in paths {
            result[path] = levels.lazy.map { name in (name, name(path)) }
                .first { name, candidate in paths.filter { name($0) == candidate }.count == 1 }?.1 ?? path
        }
        return result
    }

    /// Fenêtres regroupées par `resetsAt` (à 60 s près) : (fin, % final), triées par fin.
    static func windows(_ name: String, in readings: [LimitReading]) -> [(end: Double, pct: Double)] {
        var groups: [(end: Double, pct: Double)] = []
        for w in readings.compactMap({ $0.limits[name] }).sorted(by: { $0.resetsAt < $1.resetsAt }) {
            if let last = groups.last, w.resetsAt - last.end <= LimitRules.sameWindowTolerance {
                groups[groups.count - 1] = (w.resetsAt, max(last.pct, w.usedPercentage))
            } else {
                groups.append((w.resetsAt, w.usedPercentage))
            }
        }
        return groups
    }
}
