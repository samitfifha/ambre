import Foundation

/// Textes de la fenêtre Historique, en français quelle que soit la langue du Mac.
public enum HistoryFormat {
    private static let french = Locale(identifier: "fr_FR")

    private static func string(_ date: Date, _ format: String, _ timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = french
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    /// « semaine du 20 nov. »
    public static func weekTitle(_ start: Date, timeZone: TimeZone = .current) -> String {
        "semaine du \(string(start, "d MMM", timeZone))"
    }

    /// « ≈ 12,40 $ »
    public static func cost(_ usd: Double) -> String {
        "≈ \(usd.formatted(.number.precision(.fractionLength(2)).locale(french))) $"
    }

    /// Valeur courte d'un jour : « 4 % », « <1 % », « ≈ 12 $ » sans % connu, « – » sans usage.
    public static func dayValue(_ usage: DayUsage?) -> String {
        guard let usage, usage.costUSD > 0 else { return "–" }
        guard let share = usage.share else { return "≈ \(Int(usage.costUSD.rounded())) $" }
        return share < 0.5 ? "<1 %" : "\(Int(share.rounded())) %"
    }

    /// « lundi », « mardi »…
    public static func weekday(_ date: Date, timeZone: TimeZone = .current) -> String {
        string(date, "EEEE", timeZone)
    }

    /// « décembre 2026 »
    public static func month(_ date: Date, timeZone: TimeZone = .current) -> String {
        string(date, "LLLL yyyy", timeZone)
    }

    /// « 28 % » ou « % inconnu »
    public static func share(_ points: Double?) -> String {
        guard let points else { return "% inconnu" }
        return "\(Int(points.rounded())) %"
    }

    /// « à ce rythme : ~45 % à la remise à zéro » ou « à ce rythme, limite atteinte jeudi vers 14 h »
    public static func pace(_ pace: WeekPace, timeZone: TimeZone = .current) -> String {
        switch pace {
        case .projected(let percent):
            return "à ce rythme : ~\(Int(percent.rounded())) % à la remise à zéro"
        case .limitReached(let date):
            return "à ce rythme, limite atteinte \(string(date, "EEEE", timeZone).lowercased()) vers \(string(date, "H", timeZone)) h"
        }
    }

    /// « site-vitrine 6 % · claude-feu 3 % · autres 5 % » ; le coût à la place d'une part inconnue.
    public static func topLine(_ preview: WeekPreview) -> String? {
        guard !preview.top.isEmpty else { return nil }
        var parts = preview.top.map { "\($0.name) \($0.share.map { share($0) } ?? cost($0.costUSD))" }
        if preview.hasOthers {
            parts.append("autres \(preview.othersShare.map { share($0) } ?? cost(preview.othersCostUSD))")
        }
        return parts.joined(separator: " · ")
    }

    /// « jeu. 20 nov., 9 h 00 – 14 h 00 »
    public static func windowTitle(_ w: WindowSummary, timeZone: TimeZone = .current) -> String {
        "\(string(w.start, "EEE d MMM", timeZone)), \(string(w.start, "H 'h' mm", timeZone)) – \(string(w.end, "H 'h' mm", timeZone))"
    }

    /// « remise à zéro à 14 h 30 » aujourd'hui, « … demain à 9 h 00 » ou « … jeudi à 9 h 00 » sinon, en heure locale.
    public static func resetText(_ date: Date, now: Date = .now, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "fr_FR")
        formatter.timeZone = timeZone
        formatter.dateFormat = "H 'h' mm"
        let time = formatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return "remise à zéro à \(time)" }
        if calendar.isDate(date, inSameDayAs: calendar.date(byAdding: .day, value: 1, to: now) ?? now) {
            return "remise à zéro demain à \(time)"
        }
        formatter.dateFormat = "EEEE"
        return "remise à zéro \(formatter.string(from: date).lowercased()) à \(time)"
    }
}
