import AmbreKit
import Darwin
import Foundation
import Observation

@MainActor @Observable
final class SessionModel {
    private(set) var snapshot = Snapshot.empty
    private var refreshError: String?
    private var openError: String?

    /// Appelé à chaque relevé réussi, même sans changement.
    @ObservationIgnored var onLimits: (([Snapshot.Gauge]) -> Void)?

    var errorMessage: String? { openError ?? refreshError }

    private static let refreshInterval: TimeInterval = 10
    private static let burstDelay = Duration.milliseconds(200)

    private let root: URL
    @ObservationIgnored private var folderWatcher: DispatchSourceFileSystemObject?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var pendingRefresh: Task<Void, Never>?
    @ObservationIgnored private var computing = false
    @ObservationIgnored private var needsAnotherRefresh = false

    init(root: URL = Store.defaultRoot) {
        self.root = root
        watchSessionsFolder()
        // Le minuteur met à jour les durées, repère les terminaux fermés et rattrape un dossier créé plus tard.
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                if self?.folderWatcher == nil { self?.watchSessionsFolder() }
                self?.refresh()
            }
        }
        refresh()
    }

    /// Regroupe les rafales : une seule lecture est programmée à la fois. Le calcul se fait hors du fil principal.
    /// Une demande reçue pendant le calcul en relance un après sa publication : jamais deux calculs à la fois,
    /// donc jamais de résultats publiés dans le désordre.
    func refresh() {
        guard pendingRefresh == nil else {
            if computing { needsAnotherRefresh = true }
            return
        }
        let root = root
        pendingRefresh = Task {
            try? await Task.sleep(for: Self.burstDelay)
            computing = true
            let result = await Task.detached { Result { try Self.compute(root: root) } }.value
            computing = false
            pendingRefresh = nil
            defer {
                if needsAnotherRefresh {
                    needsAnotherRefresh = false
                    refresh()
                }
            }
            switch result {
            case .success(let snapshot):
                self.snapshot = snapshot
                onLimits?(snapshot.limits)
                refreshError = nil
            case .failure(let error):
                refreshError = error.localizedDescription
            }
        }
    }

    func open(_ row: Snapshot.Row) {
        let root = root
        Task {
            // `run` peut attendre la demande d'autorisation d'Automation : jamais sur le fil principal.
            let result = await Task.detached { Result { try Self.open(id: row.id, root: root) } }.value
            switch result {
            case .success: openError = nil
            case .failure(let error): openError = error.localizedDescription
            }
        }
    }

    nonisolated private static func compute(root: URL) throws -> Snapshot {
        let store = try Store(root: root)
        let sessions = store.sessions()
        let alive = SystemProbe.aliveSessions(sessions)
        let now = Date().timeIntervalSince1970
        for session in sessions where SnapshotBuilder.isExpired(session, alive: alive, now: now) {
            // Relue sous verrou : une session revenue à la vie entre-temps est gardée.
            try? store.updateSession(session.id) { current in
                current.flatMap { SnapshotBuilder.isExpired($0, alive: alive, now: now) ? nil : $0 }
            }
        }
        return SnapshotBuilder.build(sessions: sessions, limits: store.limits(), alive: alive, now: now)
    }

    nonisolated private static func open(id: String, root: URL) throws {
        guard let session = try Store(root: root).session(id) else {
            throw TerminalError.failed("Cette session n'existe plus.")
        }
        let ended = SnapshotBuilder.isEnded(session, alive: SystemProbe.aliveSessions([session]))
        try TerminalCommand.run(try TerminalCommand.make(for: session, ended: ended))
    }

    private func watchSessionsFolder() {
        let descriptor = Darwin.open(root.appendingPathComponent("sessions").path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let watcher = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: .write, queue: .main
        )
        watcher.setEventHandler { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
        watcher.setCancelHandler { close(descriptor) }
        watcher.resume()
        folderWatcher = watcher
    }
}
