import Foundation
import Testing
@testable import AmbreKit

@Suite struct DayUsageTests {
    var utc: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    func date(_ iso: String) -> Date { try! Date(iso, strategy: .iso8601) }

    @Test func weekSplitsItsPercentByDayLikeProjects() {
        // Semaine du mardi 15 déc. 13 h au mardi 22 déc. 13 h, 20 % ; 30 $ le 16, 10 $ le 17.
        let reset = date("2026-12-22T13:00:00Z").timeIntervalSince1970
        let readings = [LimitReading(t: reset - 86_400, limits: ["seven_day": LimitWindow(usedPercentage: 20, resetsAt: reset)])]
        let costs = [CostEntry(t: date("2026-12-16T09:00:00Z").timeIntervalSince1970, r: "1", project: "/a", usd: 20),
                     CostEntry(t: date("2026-12-16T22:00:00Z").timeIntervalSince1970, r: "2", project: "/b", usd: 10),
                     CostEntry(t: date("2026-12-17T08:00:00Z").timeIntervalSince1970, r: "3", project: "/a", usd: 10)]
        let week = HistorySummary.weeks(readings: readings, costs: costs, now: date("2026-12-17T10:00:00Z"), calendar: utc)[0]
        #expect(week.days == [DayUsage(day: date("2026-12-16T00:00:00Z"), costUSD: 30, share: 15),
                              DayUsage(day: date("2026-12-17T00:00:00Z"), costUSD: 10, share: 5)])
    }

    @Test func unknownPercentKeepsCostOnly() {
        let costs = [CostEntry(t: date("2026-12-16T09:00:00Z").timeIntervalSince1970, r: "1", project: "/a", usd: 12)]
        let week = HistorySummary.weeks(readings: [], costs: costs, now: date("2026-12-17T10:00:00Z"), calendar: utc)[0]
        #expect(week.days == [DayUsage(day: date("2026-12-16T00:00:00Z"), costUSD: 12, share: nil)])
    }

    @Test func dayCutByResetAddsBothParts() {
        let d = date("2026-12-15T00:00:00Z")
        func w(_ days: [DayUsage]) -> WeekSummary {
            WeekSummary(start: d, end: d, isCurrent: false, usedPercentage: nil, projects: [], fiveHour: [], totalCostUSD: 0, days: days)
        }
        let old = DayUsage(day: date("2026-11-01T00:00:00Z"), costUSD: 1, share: 1)
        let merged = WidgetContent.mergedDays(
            [w([DayUsage(day: d, costUSD: 2, share: 3)]), w([DayUsage(day: d, costUSD: 4, share: nil), old])],
            since: date("2026-11-05T00:00:00Z"))
        #expect(merged == [DayUsage(day: d, costUSD: 6, share: 3)])
    }

    @Test func makeKeepsSixWeeksOfDays() {
        let now = date("2026-12-17T10:00:00Z")
        let kept = DayUsage(day: date("2026-11-06T00:00:00Z"), costUSD: 1, share: 1)
        let dropped = DayUsage(day: date("2026-11-05T00:00:00Z"), costUSD: 1, share: 1)
        let week = WeekSummary(start: now, end: now, isCurrent: true, usedPercentage: 1, projects: [], fiveHour: [],
                               totalCostUSD: 2, days: [dropped, kept])
        #expect(WidgetContent.make(limits: [], weeks: [week], now: now, calendar: utc).days == [kept])
    }

    @Test func oldFileWithoutDaysStillDecodes() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"{"version":1,"writtenAt":1800000000}"#.utf8).write(to: url)
        let content = try #require(WidgetContent.read(from: url))
        #expect(content.days == nil && content.usage(on: .now, calendar: utc) == nil)
    }

    @Test func dayValues() {
        let d = date("2026-12-16T00:00:00Z")
        #expect(HistoryFormat.dayValue(nil) == "–")
        #expect(HistoryFormat.dayValue(DayUsage(day: d, costUSD: 0, share: 0)) == "–")
        #expect(HistoryFormat.dayValue(DayUsage(day: d, costUSD: 1, share: 0.2)) == "<1 %")
        #expect(HistoryFormat.dayValue(DayUsage(day: d, costUSD: 1, share: 3.6)) == "4 %")
        #expect(HistoryFormat.dayValue(DayUsage(day: d, costUSD: 12.4, share: nil)) == "≈ 12 $")
    }

    @Test func barIsFullAtOneSeventhAndCostUsesKnownRate() {
        let d = date("2026-12-16T00:00:00Z")
        // 10 $ pour 2 % : 5 $ par %. 241 $ ≈ 48 % → barre pleine, sans écraser les autres jours.
        let content = WidgetContent(writtenAt: d, week: nil, fiveHour: nil, projects: nil, days: [DayUsage(day: d, costUSD: 10, share: 2)])
        #expect(abs(content.level(DayUsage(day: d, costUSD: 10, share: 2)) - 0.14) < 1e-9)
        #expect(content.level(DayUsage(day: d, costUSD: 1, share: 50)) == 1)
        #expect(abs(content.level(DayUsage(day: d, costUSD: 5, share: nil)) - 0.07) < 1e-9)
        #expect(content.level(DayUsage(day: d, costUSD: 241, share: nil)) == 1)
        #expect(content.level(nil) == 0 && content.level(DayUsage(day: d, costUSD: 0, share: 0)) == 0)
        // Aucun % connu : relatif au jour le plus cher.
        let costOnly = WidgetContent(writtenAt: d, week: nil, fiveHour: nil, projects: nil, days: [DayUsage(day: d, costUSD: 40, share: nil)])
        #expect(costOnly.level(DayUsage(day: d, costUSD: 10, share: nil)) == 0.25)
    }

    @Test func weekStartsMondayAndMonthPadsToMonday() {
        let days = WidgetContent.weekDays(containing: date("2026-12-17T10:00:00Z"), calendar: utc)  // jeudi
        #expect(days.first == date("2026-12-14T00:00:00Z") && days.last == date("2026-12-20T00:00:00Z"))
        let sunday = WidgetContent.weekDays(containing: date("2026-12-20T23:00:00Z"), calendar: utc)
        #expect(sunday.first == date("2026-12-14T00:00:00Z"))
        let grid = WidgetContent.monthGrid(containing: date("2026-12-17T10:00:00Z"), calendar: utc)
        #expect(grid.prefix(1) == [nil] && grid[1] == date("2026-12-01T00:00:00Z") && grid.count == 32)  // 1er = mardi
        #expect(WidgetContent.monthGrid(containing: date("2026-02-10T00:00:00Z"), calendar: utc).count == 6 + 28)  // 1er = dimanche
    }

    @Test func spokenDaysSayNothingForEmptyDays() {
        let content = WidgetContent(writtenAt: .now, week: nil, fiveHour: nil, projects: nil,
                                    days: [DayUsage(day: date("2026-12-14T00:00:00Z"), costUSD: 1, share: 3)])
        let text = content.spokenDays([date("2026-12-14T00:00:00Z"), date("2026-12-15T00:00:00Z")], calendar: utc)
        #expect(text == "lundi 3 %, mardi rien")
    }
}
