import AppKit
import AmbreKit
import SwiftUI

/// Symbole de l'état en couleur, suivi du nombre de sessions en attente quand il y en a.
struct MenuBarLabel: View {
    let state: SessionStatus
    let waiting: Int
    let appDelegate: AppDelegate
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let style = StateStyle.of(state)
        HStack(spacing: 2) {
            Image(nsImage: Self.coloredSymbol(style))
            if waiting > 0 { Text("\(waiting)") }
        }
        .onAppear {
            // L'app est LSUIElement : sans `activate`, la fenêtre resterait derrière.
            appDelegate.openHistory = { openWindow(id: "historique"); NSApp.activate() }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(waiting > 0 ? "Ambre, \(style.label), \(waiting) en attente" : "Ambre, \(style.label)")
    }

    /// La barre de menus rend les images en modèle monochrome : une image non modèle, teinte à la main,
    /// garde sa couleur et les découpes du symbole (le « ! », la croix, la coche).
    private static func coloredSymbol(_ style: StateStyle) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        guard let symbol = NSImage(systemSymbolName: style.symbol, accessibilityDescription: style.label)?
            .withSymbolConfiguration(config) else { return NSImage() }
        let color = NSColor(style.color)
        let image = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        return image
    }
}
