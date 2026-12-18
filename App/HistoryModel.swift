import AmbreKit
import Foundation
import Observation

@MainActor @Observable
final class HistoryModel {
    private(set) var weeks: [WeekSummary] = []
    private(set) var projects: [ProjectSummary] = []
    private(set) var isCollecting = false

    @ObservationIgnored var onWeeks: (([WeekSummary]) -> Void)?

    private static let collectInterval: TimeInterval = 3600

    @ObservationIgnored private var timer: Timer?

    init() {
        timer = Timer.scheduledTimer(withTimeInterval: Self.collectInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.collect() }
        }
        collect()
    }

    /// Relit le bilan sans collecter : à l'ouverture de la fenêtre, pour voir les limites récentes.
    /// Pendant une collecte, rien : elle publie en finissant, et une relecture plus ancienne l'écraserait.
    func reload() {
        guard !isCollecting else { return }
        Task {
            let result = await Task.detached { Self.load() }.value
            publish(result)
        }
    }

    /// Une seule collecte à la fois, hors du fil principal ; le bilan est publié ensuite.
    private func collect() {
        guard !isCollecting else { return }
        isCollecting = true
        Task {
            let result = await Task.detached { () -> ([WeekSummary], [ProjectSummary])? in
                guard let store = try? Store() else { return nil }
                let projectsDir = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".claude/projects")
                _ = try? CostCollector.collect(projectsDir: projectsDir, historyDir: store.historyURL)
                return Self.load()
            }.value
            isCollecting = false
            publish(result)
        }
    }

    private func publish(_ result: ([WeekSummary], [ProjectSummary])?) {
        guard let result else { return }
        if weeks != result.0 { weeks = result.0; onWeeks?(weeks) }
        projects = result.1
    }

    nonisolated private static func load() -> ([WeekSummary], [ProjectSummary])? {
        guard let store = try? Store() else { return nil }
        let summary = HistorySummary.load(historyDir: store.historyURL)
        return (summary.weeks, summary.projects)
    }
}
