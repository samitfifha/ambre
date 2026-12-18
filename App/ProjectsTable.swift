import AmbreKit
import SwiftUI

/// Les projets en tableau triable ; ceux à 0 $ sur 4 semaines restent en bas, sous « Plus anciens ».
struct ProjectsTable: View {
    let projects: [ProjectSummary]
    @State private var order = [KeyPathComparator(\ProjectSummary.recentCostUSD, order: .reverse)]

    nonisolated static func barFraction(_ cost: Double, max: Double) -> Double { max <= 0 ? 0 : min(cost / max, 1) }

    var body: some View {
        let sorted = projects.sorted(using: order)
        let maxRecent = projects.map(\.recentCostUSD).max() ?? 0
        Table(of: ProjectSummary.self, sortOrder: $order) {
            TableColumn("Projet", value: \.name) { project in
                Text(project.name)
                    .accessibilityLabel(project.name + ", " + (project.recentShare == nil ? "% de limite inconnu"
                        : HistoryFormat.share(project.recentShare) + " de la limite") + ", " + HistoryFormat.cost(project.recentCostUSD))
            }
            .width(min: 110, ideal: 140)
            TableColumn("4 dernières semaines", value: \.recentCostUSD) { project in
                HStack {
                    ProgressView(value: Self.barFraction(project.recentCostUSD, max: maxRecent))
                    Text(Self.text(project.recentShare, project.recentCostUSD)).foregroundStyle(.secondary).fixedSize()
                }
            }
            .width(min: 220, ideal: 240)
            TableColumn("Depuis le début", value: \.totalCostUSD) { project in
                Text(Self.text(project.totalShare, project.totalCostUSD)).foregroundStyle(.secondary)
            }
            .width(min: 150)
        } rows: {
            ForEach(sorted.filter { $0.recentCostUSD > 0 }) { TableRow($0) }
            if sorted.contains(where: { $0.recentCostUSD <= 0 }) {
                Section("Plus anciens") {
                    ForEach(sorted.filter { $0.recentCostUSD <= 0 }) { TableRow($0) }
                }
            }
        }
        .monospacedDigit()
    }

    private static func text(_ share: Double?, _ cost: Double) -> String {
        share == nil ? HistoryFormat.cost(cost) : HistoryContent.shareText(share) + " · " + HistoryFormat.cost(cost)
    }
}
