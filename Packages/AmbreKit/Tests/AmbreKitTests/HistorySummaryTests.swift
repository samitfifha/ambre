import Foundation
import Testing
@testable import AmbreKit

private let day = 86_400.0
private let week = 7 * day
private let t0 = 1_767_225_600.0  // jeudi 1er janvier 2026, 0 h UTC

private var utc: Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}

private func seven(_ pct: Double, _ reset: Double) -> LimitReading {
    LimitReading(t: reset - day, limits: ["seven_day": LimitWindow(usedPercentage: pct, resetsAt: reset)])
}

private func five(_ pct: Double, _ reset: Double) -> LimitReading {
    LimitReading(t: reset - 3600, limits: ["five_hour": LimitWindow(usedPercentage: pct, resetsAt: reset)])
}

private func weeks(_ readings: [LimitReading], _ costs: [CostEntry], now: Double) -> [WeekSummary] {
    HistorySummary.weeks(readings: readings, costs: costs, now: Date(timeIntervalSince1970: now), calendar: utc)
}

@Test func weekFinalPercentAndProjectShares() {
    let e = t0 + week
    let result = weeks(
        [seven(10, e - 20), seven(40, e + 20), seven(70, e)],
        [CostEntry(t: e - 3 * day, r: "1", project: "/p/A", usd: 30),
         CostEntry(t: e - 3 * day, r: "2", project: "/p/B", usd: 10)],
        now: e - day)
    #expect(result.count == 1)
    let w = result[0]
    #expect(w.usedPercentage == 70 && w.isCurrent && w.totalCostUSD == 40)
    #expect(w.end == Date(timeIntervalSince1970: e + 20) && w.start == Date(timeIntervalSince1970: e + 20 - week))
    #expect(w.projects == [
        ProjectShare(project: "/p/A", name: "A", costUSD: 30, share: 52.5),
        ProjectShare(project: "/p/B", name: "B", costUSD: 10, share: 17.5),
    ])
}

@Test func weeksCountEachRequestOnce() {
    let e = t0 + week
    let result = weeks(
        [seven(50, e)],
        [CostEntry(t: e - 3 * day, r: "same", project: "/p/A", usd: 30),
         CostEntry(t: e - 2 * day, r: "same", project: "/p/A", usd: 30)],
        now: e - day)
    #expect(result.map(\.totalCostUSD) == [30])
    #expect(result[0].projects.map(\.costUSD) == [30])
}

@Test func weeksFillGapsAsUnknown() {
    let e1 = t0 + week, e2 = e1 + 16 * day
    let result = weeks([seven(20, e1), seven(30, e2)], [], now: e2 - day)
    #expect(result.map(\.usedPercentage) == [30, nil, nil, 20])
    #expect(result.map { $0.end.timeIntervalSince($0.start) } == [week, 2 * day, week, week])
    #expect(result[2].start == Date(timeIntervalSince1970: e1))
    #expect(result[1].end == result[0].start)
    #expect(result.map(\.isCurrent) == [true, false, false, false])
}

@Test func overlappingWeeksCountCostOnce() {
    let e1 = t0 + week, e2 = e1 + 4 * day
    let result = weeks([seven(20, e1), seven(30, e2)],
                       [CostEntry(t: e1 - day, r: "1", project: "/p/A", usd: 7)], now: e2 - day)
    #expect(result.map(\.usedPercentage) == [30, 20])
    #expect(result[0].start == Date(timeIntervalSince1970: e1))
    #expect(result.map(\.totalCostUSD) == [0, 7])
    #expect(HistorySummary.projects(result).map(\.totalCostUSD) == [7])
}

@Test func weeksBeforeFirstReadingStepBack7Days() {
    let e = t0 + 3 * week
    let start = e - week
    let result = weeks([seven(40, e)], [CostEntry(t: start - 10 * day, r: "1", project: "/p/A", usd: 5)], now: e - day)
    #expect(result.map(\.usedPercentage) == [40, nil, nil])
    #expect(result.last?.start == Date(timeIntervalSince1970: start - 2 * week))
    #expect(result.last?.projects == [ProjectShare(project: "/p/A", name: "A", costUSD: 5, share: nil)])
}

@Test func weeksWithoutReadingsUseMondays() {
    let costs = [CostEntry(t: t0, r: "1", project: "/p/A", usd: 1),
                 CostEntry(t: t0 + 9 * day, r: "2", project: "/p/A", usd: 2)]
    let result = weeks([], costs, now: t0 + 9 * day + 3600)
    #expect(result.count == 2)
    for w in result {
        let c = utc.dateComponents([.weekday, .hour, .minute], from: w.start)
        #expect(c.weekday == 2 && c.hour == 0 && c.minute == 0)
        #expect(w.usedPercentage == nil)
    }
    #expect(result.map(\.isCurrent) == [true, false])
    #expect(result.map(\.totalCostUSD) == [2, 1])
}

@Test func currentWeekWhenReadingsStopped() {
    let e = t0 + week
    let result = weeks([seven(60, e)], [], now: e + 3 * day)
    #expect(result.map(\.usedPercentage) == [nil, 60])
    #expect(result.map(\.isCurrent) == [true, false])
    #expect(result[0].start == Date(timeIntervalSince1970: e))
    #expect(result[0].end == Date(timeIntervalSince1970: e + week))
}

@Test func fiveHourWindowsAttachToTheirWeek() {
    let e = t0 + 2 * week
    let readings = [seven(50, e), five(10, e - 5 * day), five(30, e - 5 * day + 10),
                    five(50, e - 4 * day), five(20, e - 2 * day), five(80, e - 2 * day + 30),
                    five(99, e - week - day)]  // semaine d'avant
    let result = weeks(readings, [CostEntry(t: e - week - day, r: "1", project: "/p/A", usd: 1)], now: e - day)
    #expect(result.count == 2)
    #expect(result[0].fiveHour.map(\.usedPercentage) == [30, 50, 80])
    #expect(result[0].fiveHour[0] == WindowSummary(
        start: Date(timeIntervalSince1970: e - 5 * day + 10 - 5 * 3600),
        end: Date(timeIntervalSince1970: e - 5 * day + 10), usedPercentage: 30))
    #expect(result[1].fiveHour.map(\.usedPercentage) == [99])
}

@Test func projectsSumRecentAndTotal() {
    let e0 = t0
    var readings: [LimitReading] = []
    var costs: [CostEntry] = []
    for i in 1...6 {
        let e = e0 + Double(i) * week
        if i != 3 { readings.append(seven(Double(10 * i), e)) }
        costs.append(CostEntry(t: e - day, r: "a\(i)", project: "/p/A", usd: 10))
    }
    costs.append(CostEntry(t: e0 + week - day, r: "b1", project: "/p/B", usd: 10))
    let ws = weeks(readings, costs, now: e0 + 6 * week - day)
    #expect(ws.count == 6 && ws[3].usedPercentage == nil)
    #expect(HistorySummary.projects(ws) == [
        ProjectSummary(project: "/p/A", name: "A", recentCostUSD: 40, recentShare: 150, totalCostUSD: 60, totalShare: 175),
        ProjectSummary(project: "/p/B", name: "B", recentCostUSD: 0, recentShare: nil, totalCostUSD: 10, totalShare: 5),
    ])
}

@Test func displayNamesDisambiguate() {
    #expect(HistorySummary.displayNames(["/a/perso/app", "/b/travail/app", "/x/feu"])
            == ["/a/perso/app": "perso/app", "/b/travail/app": "travail/app", "/x/feu": "feu"])
    #expect(HistorySummary.displayNames(["/a/z/app", "/b/z/app"]) == ["/a/z/app": "/a/z/app", "/b/z/app": "/b/z/app"])
}

@Test func noDataNoWeeks() {
    #expect(weeks([], [], now: t0).isEmpty)
    #expect(HistorySummary.projects([]).isEmpty)
}

@Test func projectOnlyInUnknownWeeksHasNilShares() {
    let e = t0 + week
    let ws = weeks([], [CostEntry(t: e - day, r: "x", project: "/p/X", usd: 3)], now: e - day)
    let result = HistorySummary.projects(ws)
    #expect(result.map(\.project) == ["/p/X"])
    #expect(result[0].recentShare == nil && result[0].totalShare == nil)
    #expect(result[0].recentCostUSD == 3 && result[0].totalCostUSD == 3)
}
