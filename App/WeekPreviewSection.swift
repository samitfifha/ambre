import AmbreKit
import SwiftUI

/// « Cette semaine » : % actuel, barres des semaines passées, rythme et projets en tête. Un clic ouvre l'historique.
struct WeekPreviewSection: View {
    let weeks: [WeekSummary]
    let weekly: Snapshot.Gauge?
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let preview = WeekPreview.make(weeks: weeks)
        let title = "Cette semaine · \(weekly.map { "\($0.usedPercentage) %" } ?? "% inconnu")"
        let pace = weekly.flatMap {
            WeekPace.estimate(usedPercentage: Double($0.usedPercentage), resetsAt: $0.resetsAt, now: .now)
        }.map { HistoryFormat.pace($0) }
        let top = preview.flatMap { HistoryFormat.topLine($0) }
        let past = preview.map(\.pastWeeks) ?? []
        if weekly != nil || preview != nil {
            Button {
                // L'app est LSUIElement : sans `activate`, la fenêtre resterait derrière.
                openWindow(id: "historique"); NSApp.activate()
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(alignment: .bottom) {
                        Text(title).fontWeight(.semibold)
                        Spacer()
                        if !past.isEmpty { bars(past) }
                    }
                    if let pace { Text(pace).foregroundStyle(.secondary) }
                    if let top { Text(top).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail) }
                }
                .font(.caption)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel([title, past.isEmpty ? nil : barsLabel(past), pace, top].compactMap { $0 }.joined(separator: ". "))
            .accessibilityHint("Ouvre l'historique")
        }
    }

    private func bars(_ values: [Double?]) -> some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(values.indices, id: \.self) { i in
                // Inconnue : contour gris et fin ; connue : pleine. La forme, pas la couleur, porte « inconnu ».
                if let value = values[i] {
                    RoundedRectangle(cornerRadius: 1).fill(Color.accentColor)
                        .frame(width: 4, height: max(4, min(16, 16 * value / 100)))
                } else {
                    RoundedRectangle(cornerRadius: 1).strokeBorder(Color.gray, lineWidth: 1).frame(width: 4, height: 2)
                }
            }
        }
    }

    private func barsLabel(_ values: [Double?]) -> String {
        "\(values.count) \(values.count == 1 ? "semaine passée" : "semaines passées") : "
            + values.map { $0.map { HistoryFormat.share($0) } ?? "inconnu" }.joined(separator: ", ")
    }
}
