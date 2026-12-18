import AmbreKit
import Foundation
import WidgetKit

/// Écrit `widget.json` quand les jauges ou les semaines changent, et au plus une fois par heure sinon.
@MainActor final class WidgetPublisher {
    var limits: [Snapshot.Gauge] = []
    var weeks: [WeekSummary] = []

    private static let rewriteInterval: TimeInterval = 3600
    private let url: URL?
    private let reload: () -> Void
    private var last: (content: WidgetContent, writtenAt: Date)?

    init(url: URL?, reload: @escaping () -> Void = { WidgetCenter.shared.reloadAllTimelines() }) {
        self.url = url
        self.reload = reload
    }

    func publish(now: Date = .now) {
        guard let url else { return }
        var content = WidgetContent.make(limits: limits, weeks: weeks, now: now)
        // Une remise à zéro passée sort des jauges : on garde la dernière limite jusqu'au prochain relevé.
        if let old = last?.content {
            if content.week == nil, let week = old.week, week.resetsAt <= now { content.week = week }
            if content.fiveHour == nil, let five = old.fiveHour, five.resetsAt <= now { content.fiveHour = five }
        }
        let changed = !(last?.content.sameData(as: content) ?? false)
        guard changed || now.timeIntervalSince(last?.writtenAt ?? now) >= Self.rewriteInterval else { return }
        // Un échec reste silencieux : le menu continue, et la date de dernière écriture n'avance pas.
        guard (try? content.write(to: url)) != nil else { return }
        last = (content, now)
        if changed { reload() }
    }
}
