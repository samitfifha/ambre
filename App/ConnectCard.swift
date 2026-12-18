import SwiftUI

/// Remplace la liste tant que Ambre n'est pas branché à Claude Code.
struct ConnectCard: View {
    let status: Connection.Status
    let onConnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch status {
            case .connected:
                EmptyView()
            case .notInApplications:
                Label("Glisse Ambre dans le dossier Applications, puis rouvre-le.", systemImage: "folder.fill")
            case .disconnected:
                Button("Brancher Ambre à Claude Code", action: onConnect)
                    .buttonStyle(.glassProminent)
            case .failed(let message):
                Label(message, systemImage: "xmark.octagon.fill")
                    .foregroundStyle(.red)
                Button("Réessayer", action: onConnect)
                    .buttonStyle(.glass)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
    }
}
