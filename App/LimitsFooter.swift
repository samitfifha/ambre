import AmbreKit
import ServiceManagement
import SwiftUI

/// Une jauge par limite (pourcentage, heure de remise à zéro), puis l'engrenage des options.
struct LimitsFooter: View {
    let limits: [Snapshot.Gauge]
    let connected: Bool
    var weeks: [WeekSummary] = []
    let onDisconnect: () -> Void
    @Environment(\.openWindow) private var openWindow
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(limits, id: \.label) { gauge in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text(gauge.label).fontWeight(.semibold)
                            Spacer()
                            Text("\(gauge.usedPercentage) % · \(HistoryFormat.resetText(gauge.resetsAt))")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .font(.caption)
                        // Le libellé est déjà au-dessus : `labelsHidden` ne masque pas celui de `.linearCapacity`.
                        Gauge(value: Double(gauge.usedPercentage), in: 0...100) { EmptyView() }
                            .gaugeStyle(.linearCapacity)
                            .accessibilityLabel(gauge.label)
                            .tint(gauge.usedPercentage >= 90 ? .red : gauge.usedPercentage >= 70 ? .orange : .accentColor)
                    }
                }
                WeekPreviewSection(weeks: weeks, weekly: limits.first { $0.label == "semaine" })
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            optionsMenu
        }
        .padding(12)
    }

    private var optionsMenu: some View {
        Menu {
            Toggle("Ouvrir au démarrage du Mac", isOn: loginBinding)
            if connected {
                Button("Débrancher de Claude Code", action: onDisconnect)
            }
            // L'app est LSUIElement : sans `activate`, la fenêtre resterait derrière.
            Button("Historique…") { openWindow(id: "historique"); NSApp.activate() }
            Divider()
            Button("Quitter Ambre") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "gearshape.fill")
        }
        .menuIndicator(.hidden)
        .buttonStyle(.glass)
        .fixedSize()
        .accessibilityLabel("Options")
    }

    private var loginBinding: Binding<Bool> {
        Binding(get: { opensAtLogin }, set: { setOpensAtLogin($0) })
    }

    private func setOpensAtLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            NSLog("Ambre : %@", error.localizedDescription)
        }
        opensAtLogin = service.status == .enabled // état réel, même après un refus
    }
}
