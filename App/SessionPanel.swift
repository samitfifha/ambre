import AmbreKit
import SwiftUI

/// Le panneau en verre sous la barre de menus. Il ne reçoit que des valeurs : les captures s'en servent.
struct SessionPanel: View {
    let snapshot: Snapshot
    let errorMessage: String?
    let status: Connection.Status
    let migrationNotice: String?
    var weeks: [WeekSummary] = []
    var onOpen: (Snapshot.Row) -> Void = { _ in }
    var onConnect: () -> Void = {}
    var onDisconnect: () -> Void = {}

    private let maxVisibleRows = 6
    private let scrollHeight: CGFloat = 460

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 0) {
                    if status != .connected {
                        ConnectCard(status: status, onConnect: onConnect)
                    } else if snapshot.rows.isEmpty {
                        emptyState
                    } else {
                        sessionList
                    }
                    if let notice = migrationNotice {
                        note(notice, color: .secondary)
                    }
                    if let message = errorMessage {
                        note(message, color: .red)
                    }
                }
                .glassEffect(.regular, in: .rect(cornerRadius: 16))

                LimitsFooter(limits: snapshot.limits, connected: status == .connected, weeks: weeks, onDisconnect: onDisconnect)
                    .glassEffect(.regular, in: .rect(cornerRadius: 16))
            }
            .padding(10)
        }
        .frame(width: 380)
    }

    @ViewBuilder
    private var sessionList: some View {
        if snapshot.rows.count > maxVisibleRows {
            ScrollView { rows }.frame(height: scrollHeight)
        } else {
            rows
        }
    }

    private var rows: some View {
        VStack(spacing: 2) {
            ForEach(snapshot.rows) { row in
                SessionRow(row: row) { onOpen(row) }
            }
        }
        .padding(6)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Aucune session pour l'instant").fontWeight(.semibold)
            Text("Lance « claude » dans un terminal : la session apparaîtra ici.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }

    private func note(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
    }
}
