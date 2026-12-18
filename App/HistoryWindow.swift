import AmbreKit
import SwiftUI

struct HistoryWindow: View {
    let model: HistoryModel

    var body: some View {
        HistoryContent(weeks: model.weeks, projects: model.projects, isCollecting: model.isCollecting)
            .onAppear { model.reload() }
    }
}

enum HistoryItem: Hashable { case projects; case week(Date) }

/// La fenêtre sans le modèle : les captures la dessinent avec des valeurs inventées.
struct HistoryContent: View {
    let weeks: [WeekSummary]
    let projects: [ProjectSummary]
    let isCollecting: Bool
    @State private var selection: HistoryItem?

    init(weeks: [WeekSummary], projects: [ProjectSummary], isCollecting: Bool, selection: HistoryItem? = nil) {
        self.weeks = weeks; self.projects = projects; self.isCollecting = isCollecting
        _selection = State(initialValue: Self.validSelection(selection, weeks: weeks))
    }

    /// Garde la sélection si elle existe encore, sinon la semaine en cours (ou la plus récente).
    nonisolated static func validSelection(_ selection: HistoryItem?, weeks: [WeekSummary]) -> HistoryItem? {
        if selection == .projects { return selection }
        if case .week(let start) = selection, weeks.contains(where: { $0.start == start }) { return selection }
        return (weeks.first { $0.isCurrent } ?? weeks.first).map { .week($0.start) }
    }

    /// « 28 % », ou « – » quand le % est inconnu ; la note du bas l'explique une fois.
    nonisolated static func shareText(_ points: Double?) -> String { points == nil ? "–" : HistoryFormat.share(points) }

    var body: some View {
        VStack(spacing: 0) {
            if weeks.isEmpty && isCollecting {
                ProgressView("Lecture des conversations…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if weeks.isEmpty {
                ContentUnavailableView("Pas encore d'historique", systemImage: "clock",
                                       description: Text("Il se remplit pendant que vous utilisez Claude Code."))
            } else {
                NavigationSplitView {
                    List(selection: $selection) {
                        Label("Projets", systemImage: "folder").tag(HistoryItem.projects)
                        Section("Semaines") {
                            ForEach(weeks) { weekRow($0).tag(HistoryItem.week($0.start)) }
                        }
                    }
                    .navigationSplitViewColumnWidth(min: 210, ideal: 230)
                } detail: {
                    detail
                }
            }
            Text("– : % de limite inconnu (enregistré seulement depuis l'installation). Montants : équivalent API, prix du \(Pricing.updated). Les parts sont estimées au prorata du coût.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
        }
        .frame(minWidth: 640, minHeight: 440)
        // @State ne prend sa valeur qu'une fois : les semaines peuvent arriver après l'ouverture.
        .onChange(of: weeks.map(\.start)) { selection = Self.validSelection(selection, weeks: weeks) }
    }

    @ViewBuilder private var detail: some View {
        switch selection {
        case .projects:
            ProjectsTable(projects: projects)
        case .week(let start):
            if let week = weeks.first(where: { $0.start == start }) {
                WeekDetail(week: week, scale: WidgetContent(writtenAt: .now, week: nil, fiveHour: nil, projects: nil,
                                                            days: weeks.flatMap(\.days)))
            }
        case nil:
            EmptyView()
        }
    }

    private func weekRow(_ week: WeekSummary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(HistoryFormat.weekTitle(week.start)).fontWeight(.semibold)
                if week.isCurrent { Text("en cours").font(.caption).foregroundStyle(.secondary) }
            }
            if let used = week.usedPercentage {
                HStack {
                    ProgressView(value: min(used, 100), total: 100)
                    Text(HistoryFormat.share(used)).monospacedDigit()
                }
            } else {
                Text(HistoryFormat.cost(week.totalCostUSD)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([HistoryFormat.weekTitle(week.start), week.isCurrent ? "en cours" : nil,
                             week.usedPercentage.map { HistoryFormat.share($0) } ?? HistoryFormat.cost(week.totalCostUSD)]
            .compactMap { $0 }.joined(separator: ", "))
    }
}
