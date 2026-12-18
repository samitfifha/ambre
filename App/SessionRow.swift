import AmbreKit
import SwiftUI

/// Une session : état, projet en gras, détail, dernière demande (2 lignes au plus), branche git.
struct SessionRow: View {
    let row: Snapshot.Row
    let onOpen: () -> Void
    @State private var hovered = false

    var body: some View {
        let style = StateStyle.of(row.state)
        let title = row.action == .resume ? "Reprendre" : "Ouvrir"
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: style.symbol)
                .font(.title3)
                .foregroundStyle(style.color)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(row.project).fontWeight(.semibold)
                    if let tool = row.tool {
                        Text(tool.displayName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 5)
                            .background(.quaternary, in: .capsule)
                    }
                }
                Text(row.detail).font(.callout)
                if !row.lastPrompt.isEmpty {
                    Text("« \(row.lastPrompt) »")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                if !row.git.isEmpty {
                    Text(row.git).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if !(row.action == .resume && row.tool != nil) {  // « claude --resume » ne relance que Claude
                Button(title, action: onOpen)
                    .buttonStyle(.glass)
                    .controlSize(.small)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(hovered ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 10))
        .contentShape(.rect)
        .onHover { hovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(row.project)\(row.tool.map { ", \($0.displayName)" } ?? ""), \(style.label), \(row.detail)")
        // L'élément combiné cache le bouton : son action devient celle de la ligne.
        .accessibilityAction { onOpen() }
        .accessibilityAction(named: Text(title)) { onOpen() }
    }
}
