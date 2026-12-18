import AppKit

/// Reçoit `ambre://historique` (clic sur le widget), même si l'app était fermée.
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var pendingOpen = false

    /// Posé par MenuBarLabel ; une adresse reçue avant est gardée et rejouée.
    var openHistory: (() -> Void)? {
        didSet { if pendingOpen, let openHistory { pendingOpen = false; openHistory() } }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.scheme == "ambre" && $0.host == "historique" }) else { return }
        if let openHistory { openHistory() } else { pendingOpen = true }
    }
}
