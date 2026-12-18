import Foundation
import Testing
@testable import AmbreKit

@Suite struct WeekPaceTests {
    let resetsAt = Date(timeIntervalSince1970: 10_000_000)
    var start: Date { resetsAt.addingTimeInterval(-7 * 86_400) }

    @Test func paceNeedsTwelveHours() {
        #expect(WeekPace.estimate(usedPercentage: 20, resetsAt: resetsAt, now: start.addingTimeInterval(11 * 3600)) == nil)
    }

    @Test func paceNeedsOnePercent() {
        #expect(WeekPace.estimate(usedPercentage: 0.4, resetsAt: resetsAt, now: start.addingTimeInterval(3 * 86_400)) == nil)
    }

    @Test func paceOutsideWindowIsNil() {
        #expect(WeekPace.estimate(usedPercentage: 20, resetsAt: resetsAt, now: resetsAt.addingTimeInterval(1)) == nil)
        #expect(WeekPace.estimate(usedPercentage: 20, resetsAt: resetsAt, now: start.addingTimeInterval(-3600)) == nil)
    }

    @Test func paceProjectsLinearly() {
        #expect(WeekPace.estimate(usedPercentage: 20, resetsAt: resetsAt, now: start.addingTimeInterval(3.5 * 86_400)) == .projected(40))
    }

    @Test func paceReachesLimit() {
        #expect(WeekPace.estimate(usedPercentage: 50, resetsAt: resetsAt, now: start.addingTimeInterval(2 * 86_400))
                == .limitReached(start.addingTimeInterval(4 * 86_400)))
    }

    @Test func paceExactlyHundredIsProjected() {
        #expect(WeekPace.estimate(usedPercentage: 50, resetsAt: resetsAt, now: start.addingTimeInterval(3.5 * 86_400)) == .projected(100))
    }
}

@Suite struct WeekPreviewTests {
    func week(_ n: Int, current: Bool = false, pct: Double? = nil, projects: [ProjectShare] = []) -> WeekSummary {
        let start = Date(timeIntervalSince1970: Double(n) * 7 * 86_400)
        return WeekSummary(start: start, end: start.addingTimeInterval(7 * 86_400), isCurrent: current,
                           usedPercentage: pct, projects: projects, fiveHour: [], totalCostUSD: 0)
    }

    func share(_ name: String, _ cost: Double, _ share: Double?) -> ProjectShare {
        ProjectShare(project: "/p/\(name)", name: name, costUSD: cost, share: share)
    }

    @Test func previewEmptyIsNil() {
        #expect(WeekPreview.make(weeks: []) == nil)
    }

    @Test func previewPastWeeksOldestFirstMaxFive() {
        // plus récente d'abord : en cours, puis 60…10
        var weeks = [week(7, current: true, pct: 5)]
        weeks += (1...6).reversed().map { week($0, pct: Double($0) * 10) }
        #expect(WeekPreview.make(weeks: weeks)?.pastWeeks == [20, 30, 40, 50, 60])
        weeks[3] = week(4, pct: nil)
        #expect(WeekPreview.make(weeks: weeks)?.pastWeeks == [20, 30, nil, 50, 60])
    }

    @Test func previewTopTwoAndOthers() {
        let projects = [share("a", 66, 6), share("b", 40, 3), share("c", 10, 2), share("d", 20, 3)]
        let p = WeekPreview.make(weeks: [week(2, current: true, pct: 14, projects: projects)])
        #expect(p?.top == Array(projects.prefix(2)))
        #expect(p?.othersShare == 5)
        #expect(p?.othersCostUSD == 30)
        #expect(p?.hasOthers == true)
    }

    @Test func previewOthersUnknownShare() {
        let projects = [share("a", 66, nil), share("b", 40, nil), share("c", 10, nil), share("d", 20, nil)]
        let p = WeekPreview.make(weeks: [week(2, current: true, projects: projects)])
        #expect(p?.othersShare == nil)
        #expect(p?.othersCostUSD == 30)
    }

    @Test func previewFewerThanFivePastWeeks() {
        let weeks = [week(3, current: true, pct: 5), week(2, pct: 30), week(1, pct: 10)]
        #expect(WeekPreview.make(weeks: weeks)?.pastWeeks == [10, 30])
    }

    @Test func previewOthersMixedShare() {
        let projects = [share("a", 66, 6), share("b", 40, 3), share("c", 10, 2), share("d", 20, nil)]
        let p = WeekPreview.make(weeks: [week(2, current: true, pct: 14, projects: projects)])
        #expect(p?.othersShare == nil)
        #expect(p?.othersCostUSD == 30)
        #expect(p?.hasOthers == true)
    }

    @Test func previewNoProjects() {
        let p = WeekPreview.make(weeks: [week(2, current: true, pct: 3)])
        #expect(p?.top.isEmpty == true)
        #expect(p?.hasOthers == false)
    }

    @Test func previewWithoutCurrentWeek() {
        let weeks = (1...6).reversed().map { week($0, pct: Double($0) * 10) }
        let p = WeekPreview.make(weeks: weeks)
        #expect(p?.top.isEmpty == true)
        #expect(p?.pastWeeks == [20, 30, 40, 50, 60])
    }
}
