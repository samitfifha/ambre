import AmbreKit
import SwiftUI

@main
struct AmbreApp: App {
    @State private var model: SessionModel
    @State private var history: HistoryModel
    @State private var connection: Connection
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        let connection = Connection()
        connection.checkOnLaunch()
        _connection = State(initialValue: connection)
        let publisher = WidgetPublisher(url: (try? Store())?.widgetURL)
        let model = SessionModel(), history = HistoryModel()
        model.onLimits = { publisher.limits = $0; publisher.publish() }
        history.onWeeks = { publisher.weeks = $0; publisher.publish() }
        _model = State(initialValue: model)
        _history = State(initialValue: history)
    }

    var body: some Scene {
        MenuBarExtra {
            SessionPanel(
                snapshot: model.snapshot, errorMessage: model.errorMessage,
                status: connection.status, migrationNotice: connection.migrationNotice, weeks: history.weeks,
                onOpen: { model.open($0) }, onConnect: { connection.connect() },
                onDisconnect: { connection.disconnect() })
            .onAppear { model.refresh(); history.reload() }
        } label: {
            MenuBarLabel(state: model.snapshot.state, waiting: model.snapshot.waiting,
                         appDelegate: appDelegate)
        }
        .menuBarExtraStyle(.window)

        Window("Historique", id: "historique") { HistoryWindow(model: history) }
            .defaultSize(width: 560, height: 640)
            // Seulement depuis le menu : ni ouverte au lancement, ni rouverte par la restauration d'état.
            .defaultLaunchBehavior(.suppressed)
            .restorationBehavior(.disabled)
    }
}
