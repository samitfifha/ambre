import AmbreKit
import Foundation
import Testing

struct HistoryWindowTests {
    let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Paris")!; return c }()
    func date(_ s: String) -> Date { ISO8601DateFormatter().date(from: s)! }

    @Test func daysTouchedByWeek() {
        let week = WeekSummary(start: date("2026-12-15T12:00:00Z"), end: date("2026-12-22T12:00:00Z"), isCurrent: true,
                               usedPercentage: nil, projects: [], fiveHour: [], totalCostUSD: 0)
        let days = WeekDetail.days(of: week, calendar: calendar)
        #expect(days.count == 8)
        #expect(days.first == date("2026-12-14T23:00:00Z"))
        #expect(days.last == date("2026-12-21T23:00:00Z"))
    }

    @Test func weekStartingAtMidnightHasSevenDays() {
        let week = WeekSummary(start: date("2026-12-14T23:00:00Z"), end: date("2026-12-21T23:00:00Z"), isCurrent: false,
                               usedPercentage: 10, projects: [], fiveHour: [], totalCostUSD: 0)
        #expect(WeekDetail.days(of: week, calendar: calendar).count == 7)
    }

    @Test func unknownShareIsADash() {
        #expect(HistoryContent.shareText(nil) == "–")
        #expect(HistoryContent.shareText(28.4) == "28 %")
    }

    @Test func barFractionWithoutCost() {
        #expect(ProjectsTable.barFraction(0, max: 0) == 0)
        #expect(ProjectsTable.barFraction(30, max: 60) == 0.5)
    }

    @Test func selectionFallsBackToCurrentWeek() {
        let old = WeekSummary(start: date("2026-12-01T12:00:00Z"), end: date("2026-12-08T12:00:00Z"), isCurrent: false,
                              usedPercentage: 10, projects: [], fiveHour: [], totalCostUSD: 0)
        let now = WeekSummary(start: date("2026-12-15T12:00:00Z"), end: date("2026-12-22T12:00:00Z"), isCurrent: true,
                              usedPercentage: 10, projects: [], fiveHour: [], totalCostUSD: 0)
        #expect(HistoryContent.validSelection(nil, weeks: []) == nil)
        #expect(HistoryContent.validSelection(nil, weeks: [now, old]) == .week(now.start))
        #expect(HistoryContent.validSelection(.week(date("2026-11-01T12:00:00Z")), weeks: [old]) == .week(old.start))
        #expect(HistoryContent.validSelection(.week(old.start), weeks: [now, old]) == .week(old.start))
        #expect(HistoryContent.validSelection(.projects, weeks: []) == .projects)
    }
}
