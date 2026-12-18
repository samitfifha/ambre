import AmbreKit
import SwiftUI

/// Une semaine de limite : en-tête, jours en barres, projets, fenêtres de 5 h.
struct WeekDetail: View {
    let week: WeekSummary
    let scale: WidgetContent  // ne sert qu'à `level`, pour la même hauteur de barre que les widgets

    /// Les jours du calendrier qui touchent [start, end[ : 8 quand la remise à zéro tombe en pleine journée.
    nonisolated static func days(of week: WeekSummary, calendar: Calendar) -> [Date] {
        Array(sequence(first: calendar.startOfDay(for: week.start)) { calendar.date(byAdding: .day, value: 1, to: $0) }
            .prefix { $0 < week.end })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                daysChart
                if !week.projects.isEmpty { projects }
                if !week.fiveHour.isEmpty { windows }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(HistoryFormat.weekTitle(week.start)).font(.title2.weight(.semibold))
                if week.isCurrent { Text("en cours").foregroundStyle(.secondary) }
                Spacer()
                if let used = week.usedPercentage {
                    Text(HistoryFormat.share(used)).font(.title2.weight(.semibold)).monospacedDigit()
                }
            }
            if let used = week.usedPercentage {
                ProgressView(value: min(used, 100), total: 100)
                    .accessibilityLabel("Limite de la semaine")
                    .accessibilityValue(HistoryFormat.share(used))
                if week.isCurrent, let pace = WeekPace.estimate(usedPercentage: used, resetsAt: week.end, now: .now) {
                    Text(HistoryFormat.pace(pace)).foregroundStyle(.secondary)
                }
                Text(HistoryFormat.cost(week.totalCostUSD) + " équivalent API").foregroundStyle(.secondary)
            } else {
                Text(HistoryFormat.cost(week.totalCostUSD) + " équivalent API")
            }
        }
        .monospacedDigit()
    }

    private var daysChart: some View {
        let calendar = Calendar.current
        return HStack(alignment: .bottom, spacing: 10) {
            ForEach(Self.days(of: week, calendar: calendar), id: \.self) { day in
                let usage = week.days.first { calendar.isDate($0.day, inSameDayAs: day) }
                let weekday = HistoryFormat.weekday(day)
                VStack(spacing: 5) {
                    Text(HistoryFormat.dayValue(usage))
                        .font(.caption).monospacedDigit()
                        .foregroundStyle(usage == nil ? .secondary : .primary)
                    Capsule().fill(.quaternary)
                        .frame(width: 14, height: 80)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(.tint).frame(height: 80 * scale.level(usage))
                        }
                    Text(weekday.prefix(1).uppercased()).font(.caption).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(weekday) \(usage == nil ? "rien" : HistoryFormat.dayValue(usage))")
            }
        }
    }

    private var projects: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Projets").font(.headline)
            ForEach(week.projects, id: \.project) { project in
                let text = project.share == nil ? HistoryFormat.cost(project.costUSD)
                    : HistoryContent.shareText(project.share) + " · " + HistoryFormat.cost(project.costUSD)
                HStack(spacing: 10) {
                    Text(project.name).lineLimit(1).frame(width: 150, alignment: .leading)
                    ProgressView(value: week.totalCostUSD > 0 ? min(project.costUSD / week.totalCostUSD, 1) : 0)
                    Text(text).foregroundStyle(.secondary).monospacedDigit().frame(width: 120, alignment: .trailing)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(project.name), " + (project.share == nil ? "" : "\(HistoryFormat.share(project.share)) de la limite, ")
                                    + HistoryFormat.cost(project.costUSD))
            }
        }
    }

    private var windows: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Fenêtres de 5 h").font(.headline)
            ForEach(week.fiveHour, id: \.start) { window in
                HStack {
                    Text(HistoryFormat.windowTitle(window))
                    Spacer()
                    Text(HistoryFormat.share(window.usedPercentage)).foregroundStyle(.secondary)
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
    }
}
