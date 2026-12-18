import AmbreKit
import Foundation
import Testing

struct HistoryFormatTests {
    private let utc = TimeZone(identifier: "UTC")!

    private func date(_ iso: String) -> Date { try! Date(iso, strategy: .iso8601) }

    @Test func weekTitleInFrench() {
        #expect(HistoryFormat.weekTitle(date("2026-11-20T00:00:00Z"), timeZone: utc) == "semaine du 20 nov.")
    }

    @Test func costFormat() {
        #expect(HistoryFormat.cost(12.4) == "≈ 12,40 $")
        #expect(HistoryFormat.cost(0.004) == "≈ 0,00 $")
    }

    @Test func shareFormat() {
        #expect(HistoryFormat.share(27.6) == "28 %")
        #expect(HistoryFormat.share(nil) == "% inconnu")
    }

    // 2025, car le 20 novembre 2026 est un vendredi.
    @Test func windowTitleFormat() {
        let window = WindowSummary(start: date("2025-11-20T09:00:00Z"), end: date("2025-11-20T14:00:00Z"), usedPercentage: 40)
        #expect(HistoryFormat.windowTitle(window, timeZone: utc) == "jeu. 20 nov., 9 h 00 – 14 h 00")
    }

    private let paris = TimeZone(identifier: "Europe/Paris")!

    @Test func paceProjectedText() {
        #expect(HistoryFormat.pace(.projected(45.4), timeZone: paris) == "à ce rythme : ~45 % à la remise à zéro")
    }

    // Jeudi 17 décembre 2026, 14 h 10 à Paris.
    @Test func paceLimitReachedText() {
        let thursday = date("2026-12-17T13:10:00Z")
        #expect(HistoryFormat.pace(.limitReached(thursday), timeZone: paris) == "à ce rythme, limite atteinte jeudi vers 14 h")
    }

    private func share(_ name: String, _ cost: Double, _ share: Double?) -> ProjectShare {
        ProjectShare(project: name, name: name, costUSD: cost, share: share)
    }

    @Test func topLineShares() {
        let preview = WeekPreview(
            pastWeeks: [], top: [share("site-vitrine", 66.16, 6), share("claude-feu", 39.56, 3)],
            othersShare: 5, othersCostUSD: 36.10, hasOthers: true)
        #expect(HistoryFormat.topLine(preview) == "site-vitrine 6 % · claude-feu 3 % · autres 5 %")
    }

    @Test func topLineCostsWhenUnknown() {
        let preview = WeekPreview(
            pastWeeks: [], top: [share("site-vitrine", 66.16, nil), share("claude-feu", 39.56, nil)],
            othersShare: nil, othersCostUSD: 36.10, hasOthers: true)
        #expect(HistoryFormat.topLine(preview) == "site-vitrine ≈ 66,16 $ · claude-feu ≈ 39,56 $ · autres ≈ 36,10 $")
    }

    @Test func topLineWithoutOthers() {
        let preview = WeekPreview(pastWeeks: [], top: [share("claude-feu", 3, 3)], othersShare: 0, othersCostUSD: 0, hasOthers: false)
        #expect(HistoryFormat.topLine(preview) == "claude-feu 3 %")
    }

    @Test func topLineEmptyIsNil() {
        let preview = WeekPreview(pastWeeks: [], top: [], othersShare: 0, othersCostUSD: 0, hasOthers: false)
        #expect(HistoryFormat.topLine(preview) == nil)
    }

    @Test func resetTimeIsLocalHoursAndMinutes() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        #expect(HistoryFormat.resetText(Date(timeIntervalSince1970: 52_200), now: Date(timeIntervalSince1970: 3_600), timeZone: utc) == "remise à zéro à 14 h 30")
        #expect(HistoryFormat.resetText(Date(timeIntervalSince1970: 32_700), now: Date(timeIntervalSince1970: 3_600), timeZone: utc) == "remise à zéro à 9 h 05")
    }

    @Test func resetTimeNamesTheDayWhenNotToday() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let now = Date(timeIntervalSince1970: 3_600) // jeudi 1er janvier 1970, 01 h 00
        #expect(HistoryFormat.resetText(Date(timeIntervalSince1970: 86_400 + 32_400), now: now, timeZone: utc) == "remise à zéro demain à 9 h 00")
        #expect(HistoryFormat.resetText(Date(timeIntervalSince1970: 3 * 86_400 + 32_400), now: now, timeZone: utc) == "remise à zéro dimanche à 9 h 00")
    }
}
