import Testing
@testable import AmbreKit

private func merge(_ old: (Double, Double), _ new: (Double, Double), now: Double = 0) -> LimitWindow? {
    let oldLimits: Limits = ["five_hour": LimitWindow(usedPercentage: old.0, resetsAt: old.1)]
    let raw: JSONValue = ["five_hour": .object(["used_percentage": .number(new.0), "resets_at": .number(new.1)])]
    return LimitRules.merge(old: oldLimits, new: raw, now: now)["five_hour"]
}

@Test func staleValueIsIgnored() {
    #expect(merge((60, 100), (40, 100))?.usedPercentage == 60)
}

@Test func newWindowReplacesOld() {
    #expect(merge((90, 100), (2, 18_100))?.usedPercentage == 2)
}

@Test func expiredOrInvalid() {
    #expect(merge((90, 100), (90, 100), now: 200) == nil)
    #expect(LimitRules.merge(old: [:], new: ["five_hour": .null], now: 0).isEmpty)
    #expect(LimitRules.merge(old: [:], new: nil, now: 0).isEmpty)
}
