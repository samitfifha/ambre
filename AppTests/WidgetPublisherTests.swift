import AmbreKit
import Foundation
import Testing

@MainActor struct WidgetPublisherTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let file = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString).appendingPathComponent("widget.json")

    private func make(url: URL? = nil, reloads: Counter) -> WidgetPublisher {
        let publisher = WidgetPublisher(url: url ?? file, reload: { reloads.count += 1 })
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        publisher.limits = [.init(label: "semaine", usedPercentage: 40, resetsAt: now + 86_400)]
        return publisher
    }

    final class Counter { var count = 0 }

    @Test func firstPublishWritesAndReloads() {
        let reloads = Counter(), publisher = make(reloads: reloads)
        publisher.publish(now: now)
        #expect(WidgetContent.read(from: file)?.week?.usedPercentage == 40)
        #expect(reloads.count == 1)
    }

    @Test func unchangedWithinHourDoesNothing() {
        let reloads = Counter(), publisher = make(reloads: reloads)
        publisher.publish(now: now)
        publisher.publish(now: now + 600)
        #expect(reloads.count == 1)
        #expect(WidgetContent.read(from: file)?.writtenAt == now)
    }

    @Test func unchangedAfterHourRewritesSilently() {
        let reloads = Counter(), publisher = make(reloads: reloads)
        publisher.publish(now: now)
        publisher.publish(now: now + 3600)
        #expect(reloads.count == 1)
        #expect(WidgetContent.read(from: file)?.writtenAt == now + 3600)
    }

    @Test func changeReloads() {
        let reloads = Counter(), publisher = make(reloads: reloads)
        publisher.publish(now: now)
        publisher.limits[0].usedPercentage = 41
        publisher.publish(now: now + 10)
        #expect(reloads.count == 2)
    }

    @Test func unwritableFolderIsSilent() throws {
        let plain = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data().write(to: plain)
        let reloads = Counter(), publisher = make(url: plain.appendingPathComponent("widget.json"), reloads: reloads)
        publisher.publish(now: now)
        #expect(reloads.count == 0)
    }

    @Test func passedResetKeepsLastLimit() {
        let reloads = Counter(), publisher = make(reloads: reloads)
        publisher.publish(now: now)
        publisher.limits = []
        publisher.publish(now: now + 86_401)
        #expect(WidgetContent.read(from: file)?.week?.usedPercentage == 40)
        // Une limite encore à venir qui disparaît n'est pas gardée.
        publisher.limits = [.init(label: "5 h", usedPercentage: 5, resetsAt: now + 90_000)]
        publisher.publish(now: now + 86_500)
        publisher.limits = []
        publisher.publish(now: now + 86_600)
        #expect(WidgetContent.read(from: file)?.fiveHour == nil)
    }
}
