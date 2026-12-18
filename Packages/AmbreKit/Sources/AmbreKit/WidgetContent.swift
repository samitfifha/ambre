import Foundation

/// Ce que l'app écrit dans widget.json et que les widgets affichent.
public struct WidgetContent: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    private static let staleAfter = 5.0 * 3600

    public enum Kind: String, Codable, Sendable, CaseIterable { case week, fiveHour }

    public struct Limit: Codable, Equatable, Sendable {
        public var usedPercentage: Int
        public var resetsAt: Date

        public init(usedPercentage: Int, resetsAt: Date) {
            self.usedPercentage = usedPercentage; self.resetsAt = resetsAt
        }
    }

    public var version: Int
    public var writtenAt: Date
    public var week: Limit?
    public var fiveHour: Limit?
    public var projects: String?  // HistoryFormat.topLine déjà mis en forme, nil sans projets
    /// Les jours avec un coût, des 6 dernières semaines ; absent des fichiers d'avant les widgets calendrier.
    public var days: [DayUsage]?

    public init(version: Int = currentVersion, writtenAt: Date, week: Limit?, fiveHour: Limit?, projects: String?,
                days: [DayUsage]? = nil) {
        self.version = version; self.writtenAt = writtenAt; self.week = week
        self.fiveHour = fiveHour; self.projects = projects; self.days = days
    }

    public static func make(limits: [Snapshot.Gauge], weeks: [WeekSummary], now: Date,
                            calendar: Calendar = .current) -> WidgetContent {
        func limit(_ label: String) -> Limit? {
            limits.first { $0.label == label }.map { Limit(usedPercentage: $0.usedPercentage, resetsAt: $0.resetsAt) }
        }
        return WidgetContent(
            writtenAt: now, week: limit("semaine"), fiveHour: limit("5 h"),
            projects: WeekPreview.make(weeks: weeks).flatMap(HistoryFormat.topLine),
            days: mergedDays(weeks, since: calendar.date(byAdding: .day, value: -41, to: calendar.startOfDay(for: now))!))
    }

    /// Un jour coupé par une remise à zéro a une part dans chaque semaine : on les additionne.
    static func mergedDays(_ weeks: [WeekSummary], since start: Date) -> [DayUsage] {
        var merged: [Date: DayUsage] = [:]
        for d in weeks.flatMap(\.days) where d.day >= start {
            guard let old = merged[d.day] else { merged[d.day] = d; continue }
            let share = (old.share == nil && d.share == nil) ? nil : (old.share ?? 0) + (d.share ?? 0)
            merged[d.day] = DayUsage(day: d.day, costUSD: old.costUSD + d.costUSD, share: share)
        }
        return merged.values.sorted { $0.day < $1.day }
    }

    /// « lundi 3 %, mardi rien, … » pour VoiceOver.
    public func spokenDays(_ dates: [Date], calendar: Calendar) -> String {
        dates.map { "\(HistoryFormat.weekday($0, timeZone: calendar.timeZone)) \(spokenValue(on: $0, calendar: calendar))" }
            .joined(separator: ", ")
    }

    public func spokenValue(on day: Date, calendar: Calendar) -> String {
        let value = HistoryFormat.dayValue(usage(on: day, calendar: calendar))
        return value == "–" ? "rien" : value
    }

    public func usage(on day: Date, calendar: Calendar) -> DayUsage? {
        days?.first { calendar.isDate($0.day, inSameDayAs: day) }
    }

    /// Hauteur d'une barre de jour, de 0 à 1 : pleine à 100/7 % de la limite hebdo (le rythme qui
    /// l'atteint en sept jours), donc un jour très cher n'écrase plus les autres. Sans % connu, le coût
    /// est converti au taux $ par % des jours qui ont les deux ; sans aucun taux, relatif au jour le plus cher.
    public func level(_ usage: DayUsage?) -> Double {
        guard let usage, usage.costUSD > 0 || (usage.share ?? 0) > 0 else { return 0 }
        let all = days ?? []
        if let share = usage.share { return min(share * 7 / 100, 1) }
        let known = all.filter { $0.share != nil && $0.costUSD > 0 }
        let knownCost = known.reduce(0) { $0 + $1.costUSD }
        let knownShare = known.reduce(0) { $0 + ($1.share ?? 0) }
        if knownCost > 0, knownShare > 0 { return min(usage.costUSD * knownShare / knownCost * 7 / 100, 1) }
        let top = all.map(\.costUSD).max() ?? 0
        return top > 0 ? min(usage.costUSD / top, 1) : 0
    }

    /// Lundi à dimanche de la semaine du calendrier qui contient `now`.
    public static func weekDays(containing now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        let monday = calendar.date(byAdding: .day, value: -((calendar.component(.weekday, from: today) + 5) % 7), to: today)!
        return (0..<7).map { calendar.date(byAdding: .day, value: $0, to: monday)! }
    }

    /// Les jours du mois de `now`, précédés de nil pour que le 1er tombe sous son jour (lundi en premier).
    public static func monthGrid(containing now: Date, calendar: Calendar) -> [Date?] {
        let first = calendar.date(from: calendar.dateComponents([.year, .month], from: now))!
        let count = calendar.range(of: .day, in: .month, for: first)!.count
        let lead = (calendar.component(.weekday, from: first) + 5) % 7
        return Array(repeating: nil, count: lead) + (0..<count).map { calendar.date(byAdding: .day, value: $0, to: first)! }
    }

    /// Égalité hors `writtenAt`.
    public func sameData(as other: WidgetContent) -> Bool {
        var copy = other
        copy.writtenAt = writtenAt
        return self == copy
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public func write(to url: URL) throws {
        try Store.write(Self.encoder.encode(self), to: url)
    }

    /// nil si le fichier est absent, illisible ou d'une autre version.
    public static func read(from url: URL) -> WidgetContent? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let content = try? decoder.decode(WidgetContent.self, from: data), content.version == currentVersion else { return nil }
        return content
    }

    /// Le vrai dossier personnel, même dans le bac à sable où `homeDirectoryForCurrentUser` est le conteneur.
    public static var userFileURL: URL {
        let home = getpwuid(getuid()).map { URL(fileURLWithPath: String(cString: $0.pointee.pw_dir)) }
            ?? FileManager.default.homeDirectoryForCurrentUser
        return home.appendingPathComponent(".ambre/widget.json")
    }

    public func limit(_ kind: Kind) -> Limit? { kind == .week ? week : fiveHour }

    private func live(_ kind: Kind, now: Date) -> Limit? { limit(kind).flatMap { $0.resetsAt > now ? $0 : nil } }

    public func percentText(_ kind: Kind, now: Date) -> String {
        guard let limit = limit(kind) else { return "pas encore de relevé" }
        return limit.resetsAt > now ? "\(limit.usedPercentage) %" : "0 % · remise à zéro faite"
    }

    public func resetText(_ kind: Kind, now: Date, timeZone: TimeZone) -> String? {
        live(kind, now: now).map { HistoryFormat.resetText($0.resetsAt, now: now, timeZone: timeZone) }
    }

    private func pace(now: Date) -> WeekPace? {
        live(.week, now: now).flatMap {
            WeekPace.estimate(usedPercentage: Double($0.usedPercentage), resetsAt: $0.resetsAt, now: now)
        }
    }

    public func paceText(now: Date, timeZone: TimeZone) -> String? {
        pace(now: now).map { HistoryFormat.pace($0, timeZone: timeZone) }
    }

    public func staleText(now: Date) -> String? {
        let age = now.timeIntervalSince(writtenAt)
        guard age > Self.staleAfter else { return nil }
        let hours = Int(age / 3600)
        return "dernière mise à jour il y a " + (hours >= 24 ? "\(hours / 24) j" : "\(hours) h")
    }

    public func spoken(_ kind: Kind, now: Date, timeZone: TimeZone) -> String {
        var parts = [percentText(kind, now: now)]
        if limit(kind) != nil {
            parts += [resetText(kind, now: now, timeZone: timeZone)].compactMap { $0 }
            if kind == .week, staleText(now: now) == nil {
                switch pace(now: now) {
                case .projected(let percent): parts.append("à ce rythme environ \(Int(percent.rounded())) %")
                case .limitReached: parts.append(paceText(now: now, timeZone: timeZone)!)
                case nil: break
                }
            }
        }
        return (kind == .week ? "Semaine" : "5 h") + " : " + parts.joined(separator: ", ")
    }

    /// Phrase lue pour le petit widget : la limite, puis l'ancienneté si le relevé est vieux.
    public func smallLabel(kind: Kind, now: Date, timeZone: TimeZone) -> String {
        ([spoken(kind, now: now, timeZone: timeZone), staleText(now: now)].compactMap { $0 }).joined(separator: ". ")
    }

    /// Phrase lue pour le moyen widget : les deux limites, l'ancienneté si besoin, puis les projets.
    public func mediumLabel(now: Date, timeZone: TimeZone) -> String {
        ([spoken(.week, now: now, timeZone: timeZone), spoken(.fiveHour, now: now, timeZone: timeZone),
          staleText(now: now), projects].compactMap { $0 }).joined(separator: ". ")
    }

    /// Une entrée par heure depuis `now`, jusqu'à `next` compris ; sans `next`, 24 heures.
    public static func timelineDates(from now: Date, until next: Date?) -> [Date] {
        guard let next else { return (0..<24).map { now.addingTimeInterval(Double($0) * 3600) } }
        let hours = Array(sequence(first: now) { $0.addingTimeInterval(3600) }.prefix { $0 < next })
        return hours + [next]
    }

    /// Le plus proche : une remise à zéro à venir, ou le moment où le fichier devient vieux.
    public func nextRefresh(after now: Date) -> Date? {
        ([week?.resetsAt, fiveHour?.resetsAt, writtenAt.addingTimeInterval(Self.staleAfter)].compactMap { $0 })
            .filter { $0 > now }.min()
    }
}
