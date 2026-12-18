import Foundation
import Testing
@testable import AmbreKit

@Suite struct WidgetContentTests {
    let utc = TimeZone(identifier: "UTC")!
    let now = date("2026-12-17T10:00:00Z")
    var week: WidgetContent.Limit { .init(usedPercentage: 15, resetsAt: date("2026-12-22T13:00:00Z")) }
    var five: WidgetContent.Limit { .init(usedPercentage: 15, resetsAt: date("2026-12-17T14:20:00Z")) }
    var content: WidgetContent { at(writtenAt: now) }
    var expired: WidgetContent { WidgetContent(writtenAt: now, week: week, fiveHour: .init(usedPercentage: 90, resetsAt: now), projects: nil) }
    var noFiveHour: WidgetContent { WidgetContent(writtenAt: now, week: week, fiveHour: nil, projects: nil) }
    var onlyWeek: WidgetContent { noFiveHour }
    var staleAndExpired: WidgetContent {
        WidgetContent(writtenAt: now - 6 * 3600, week: .init(usedPercentage: 1, resetsAt: now), fiveHour: .init(usedPercentage: 1, resetsAt: now), projects: nil)
    }

    func at(writtenAt: Date) -> WidgetContent { WidgetContent(writtenAt: writtenAt, week: week, fiveHour: five, projects: nil) }

    static func date(_ iso: String) -> Date { try! Date(iso, strategy: .iso8601) }
    func date(_ iso: String) -> Date { Self.date(iso) }

    func summary(projects: [ProjectShare]) -> WeekSummary {
        WeekSummary(start: date("2026-12-15T13:00:00Z"), end: date("2026-12-22T13:00:00Z"), isCurrent: true,
                    usedPercentage: 15, projects: projects, fiveHour: [], totalCostUSD: 1)
    }

    @Test func makeKeepsBothGaugesAndTopLine() {
        let weeks = [summary(projects: [ProjectShare(project: "/a", name: "alpha", costUSD: 1, share: 6)])]
        let gauges = [Snapshot.Gauge(label: "5 h", usedPercentage: 15, resetsAt: five.resetsAt),
                      Snapshot.Gauge(label: "semaine", usedPercentage: 15, resetsAt: week.resetsAt),
                      Snapshot.Gauge(label: "autre", usedPercentage: 1, resetsAt: week.resetsAt)]
        let made = WidgetContent.make(limits: gauges, weeks: weeks, now: now)
        #expect(made.week == week && made.fiveHour == five)
        #expect(made.projects == HistoryFormat.topLine(WeekPreview.make(weeks: weeks)!))
        #expect(made.version == 1 && made.writtenAt == now)
    }

    @Test func makeWithoutProjectsHasNoProjectsLine() {
        #expect(WidgetContent.make(limits: [], weeks: [summary(projects: [])], now: now).projects == nil)
    }

    @Test func sameDataIgnoresWrittenAt() {
        #expect(content.sameData(as: at(writtenAt: now + 60)))
        #expect(!content.sameData(as: noFiveHour))
    }

    @Test func roundTripsThroughFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("widget.json")
        let value = WidgetContent(writtenAt: now, week: week, fiveHour: five, projects: "alpha 6 %")
        try value.write(to: url)
        #expect(WidgetContent.read(from: url) == value)
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
    }

    @Test func unreadableFileIsNil() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("widget.json")
        #expect(WidgetContent.read(from: url) == nil)
        for text in ["", "{", #"{"version":2,"writtenAt":0}"#] {
            try text.write(to: url, atomically: true, encoding: .utf8)
            #expect(WidgetContent.read(from: url) == nil)
        }
        var future = content
        future.version = 2
        try future.write(to: url)
        #expect(WidgetContent.read(from: url) == nil)
    }

    @Test func userFileURLIsInRealHome() {
        #expect(WidgetContent.userFileURL.path.hasSuffix("/.ambre/widget.json"))
    }

    @Test func percentTexts() {
        #expect(content.percentText(.week, now: now) == "15 %")
        #expect(expired.percentText(.fiveHour, now: now) == "0 % · remise à zéro faite")
        #expect(noFiveHour.percentText(.fiveHour, now: now) == "pas encore de relevé")
        #expect(expired.resetText(.fiveHour, now: now, timeZone: utc) == nil)
    }

    @Test func paceUsesMenuEstimate() {
        #expect(content.paceText(now: now, timeZone: utc) == "à ce rythme : ~56 % à la remise à zéro")
        #expect(staleAndExpired.paceText(now: now, timeZone: utc) == nil)
    }

    @Test func staleAfterFiveHours() {
        #expect(at(writtenAt: now - 5 * 3600).staleText(now: now) == nil)
        #expect(at(writtenAt: now - 6 * 3600).staleText(now: now) == "dernière mise à jour il y a 6 h")
        #expect(at(writtenAt: now - 30 * 3600).staleText(now: now) == "dernière mise à jour il y a 1 j")
    }

    @Test func spokenSentence() {
        #expect(content.spoken(.week, now: now, timeZone: utc)
            == "Semaine : 15 %, remise à zéro mardi à 13 h 00, à ce rythme environ 56 %")
        #expect(content.spoken(.fiveHour, now: now, timeZone: utc) == "5 h : 15 %, remise à zéro à 14 h 20")
        #expect(noFiveHour.spoken(.fiveHour, now: now, timeZone: utc) == "5 h : pas encore de relevé")
        #expect(expired.spoken(.fiveHour, now: now, timeZone: utc) == "5 h : 0 % · remise à zéro faite")
    }

    @Test func nextRefreshIsEarliestOfResetAndStaleness() {
        #expect(content.nextRefresh(after: now) == date("2026-12-17T14:20:00Z"))
        #expect(onlyWeek.nextRefresh(after: now) == date("2026-12-17T15:00:00Z"))
        #expect(staleAndExpired.nextRefresh(after: now) == nil)
    }

    @Test func labelsComposeOnceAndHidePaceWhenStale() {
        let withProjects = WidgetContent(writtenAt: now, week: week, fiveHour: five, projects: "alpha 6 % · beta 3 %")
        let stale = WidgetContent(writtenAt: now - 6 * 3600, week: week, fiveHour: five, projects: "alpha 6 % · beta 3 %")
        #expect(content.smallLabel(kind: .fiveHour, now: now, timeZone: utc) == "5 h : 15 %, remise à zéro à 14 h 20")
        #expect(withProjects.mediumLabel(now: now, timeZone: utc)
            == "Semaine : 15 %, remise à zéro mardi à 13 h 00, à ce rythme environ 56 %. 5 h : 15 %, remise à zéro à 14 h 20. alpha 6 % · beta 3 %")
        #expect(stale.smallLabel(kind: .week, now: now, timeZone: utc)
            == "Semaine : 15 %, remise à zéro mardi à 13 h 00. dernière mise à jour il y a 6 h")
        #expect(stale.mediumLabel(now: now, timeZone: utc)
            == "Semaine : 15 %, remise à zéro mardi à 13 h 00. 5 h : 15 %, remise à zéro à 14 h 20. dernière mise à jour il y a 6 h. alpha 6 % · beta 3 %")
    }

    @Test func timelineDatesAreHourlyUpToNext() {
        let h = 3600.0
        #expect(WidgetContent.timelineDates(from: now, until: now + 2.5 * h) == [now, now + h, now + 2 * h, now + 2.5 * h])
        #expect(WidgetContent.timelineDates(from: now, until: now + h) == [now, now + h])
        #expect(WidgetContent.timelineDates(from: now, until: nil).count == 24)
        #expect(WidgetContent.timelineDates(from: now, until: nil).last == now + 23 * h)
    }
}
