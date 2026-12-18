import AmbreKit
import SwiftUI

/// Le seul endroit qui associe un état à un symbole, une couleur et un libellé (barre, panneau, futurs widgets).
/// Chaque état a sa propre forme de symbole, pas seulement sa couleur.
struct StateStyle {
    let symbol: String
    let color: Color
    let label: String

    static func of(_ state: SessionStatus) -> StateStyle {
        switch state {
        case .waiting: StateStyle(symbol: "exclamationmark.bubble.fill", color: .orange, label: "attend ta réponse")
        case .error: StateStyle(symbol: "xmark.octagon.fill", color: .red, label: "erreur")
        case .working: StateStyle(symbol: "progress.indicator", color: .green, label: "travaille")
        case .done: StateStyle(symbol: "checkmark.circle.fill", color: .gray, label: "terminé")
        }
    }
}
