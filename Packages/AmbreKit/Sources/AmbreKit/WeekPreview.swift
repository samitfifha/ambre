import Foundation

public enum WeekPace: Equatable, Sendable {
    case projected(Double)  // % prévu à la remise à zéro
    case limitReached(Date)  // l'extrapolation atteint 100 % avant la remise à zéro

    /// Extrapolation linéaire ; nil trop tôt dans la fenêtre, hors fenêtre, ou sous 1 %.
    public static func estimate(usedPercentage: Double, resetsAt: Date, now: Date) -> WeekPace? {
        let start = resetsAt.addingTimeInterval(-HistorySummary.weekLength)
        let elapsed = now.timeIntervalSince(start)
        guard elapsed >= 12 * 3600, now < resetsAt, usedPercentage >= 1 else { return nil }
        let projected = usedPercentage * HistorySummary.weekLength / elapsed
        return projected > 100
            ? .limitReached(start.addingTimeInterval(elapsed * 100 / usedPercentage))
            : .projected(projected)
    }
}

public struct WeekPreview: Equatable, Sendable {
    public var pastWeeks: [Double?]  // % final, plus ancienne d'abord, au plus 5
    public var top: [ProjectShare]  // au plus 2, de la semaine en cours
    public var othersShare: Double?  // nil si une des parts du reste est inconnue
    public var othersCostUSD: Double
    public var hasOthers: Bool

    public init(pastWeeks: [Double?], top: [ProjectShare], othersShare: Double?, othersCostUSD: Double, hasOthers: Bool) {
        self.pastWeeks = pastWeeks; self.top = top; self.othersShare = othersShare
        self.othersCostUSD = othersCostUSD; self.hasOthers = hasOthers
    }

    /// `weeks` : de la plus récente à la plus ancienne.
    public static func make(weeks: [WeekSummary]) -> WeekPreview? {
        guard !weeks.isEmpty else { return nil }
        let projects = weeks.first(where: \.isCurrent)?.projects ?? []
        let rest = projects.dropFirst(2)
        return WeekPreview(
            pastWeeks: weeks.filter { !$0.isCurrent }.prefix(5).reversed().map(\.usedPercentage),
            top: Array(projects.prefix(2)),
            othersShare: rest.isEmpty ? 0 : rest.reduce(Double?.some(0)) { sum, p in sum.flatMap { s in p.share.map { s + $0 } } },
            othersCostUSD: rest.reduce(0) { $0 + $1.costUSD },
            hasOthers: !rest.isEmpty)
    }
}
