import AppKit
import AmbreKit
import AmbreWidgetViews
import SwiftUI
import Testing

/// Captures du panneau pour l'auteur et le README, sur des vues factices (jamais ~/.ambre).
/// `TEST_RUNNER_AMBRE_CAPTURES=<dossier> xcodebuild test … -only-testing:AmbreTests/Captures` ; sans la variable, le test est ignoré.
@MainActor
struct Captures {
    nonisolated private static let folder = ProcessInfo.processInfo.environment["AMBRE_CAPTURES"]

    private static func at(_ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date())!
    }

    private static let gauges = [
        Snapshot.Gauge(label: "5 h", usedPercentage: 42, resetsAt: at(14, 30)),
        Snapshot.Gauge(label: "semaine", usedPercentage: 78, resetsAt: at(9, 5)),
    ]

    private static func row(_ id: String, _ state: SessionStatus, _ detail: String, prompt: String = "",
                            git: String = "", action: Snapshot.Action = .open) -> Snapshot.Row {
        Snapshot.Row(id: id, project: id, state: state, detail: detail, lastPrompt: prompt, git: git, action: action)
    }

    private static let fourStates = Snapshot(state: .waiting, waiting: 1, rows: [
        row("ambre", .waiting, "veut lancer Bash", prompt: "Ajoute les jauges des limites dans le pied du panneau",
            git: "claude-feu-produit · 3 fichiers modifiés"),
        row("site-perso", .error, "erreur de l'API", prompt: "Corrige le déploiement", git: "main"),
        row("recettes", .working, "travaille depuis 4 min",
            prompt: "Réécris le parseur d'ingrédients pour accepter les fractions et les unités anglaises, puis ajoute des tests pour chaque cas",
            git: "parseur · 1 fichier modifié"),
        row("notes", .done, "terminé il y a 12 min", git: "main"),
    ], limits: gauges)

    private static let resume = Snapshot(state: .working, waiting: 0, rows: [
        row("recettes", .working, "travaille depuis 1 min", prompt: "Lance les tests", git: "parseur"),
        row("blog", .done, "fermée il y a 2 h", prompt: "Écris l'article sur Liquid Glass", git: "brouillon",
            action: .resume),
        row("dotfiles", .done, "fermée il y a 3 j", prompt: "Range la configuration de zsh", action: .resume),
    ], limits: gauges)

    private static let fullGauges = Snapshot(state: .done, waiting: 0, rows: [], limits: [
        Snapshot.Gauge(label: "5 h", usedPercentage: 95, resetsAt: at(16, 0)),
        Snapshot.Gauge(label: "semaine", usedPercentage: 71, resetsAt: at(8, 45)),
    ])

    private static let empty = Snapshot(state: .done, waiting: 0, rows: [], limits: gauges)

    private static let fakeWeeks: [WeekSummary] = {
        let day: TimeInterval = 86400
        let p = { (n: String, c: Double, s: Double?) in ProjectShare(project: n, name: n, costUSD: c, share: s) }
        let current = WeekSummary(
            start: Date().addingTimeInterval(-3 * day), end: Date().addingTimeInterval(4 * day), isCurrent: true,
            usedPercentage: 14, projects: [p("site-vitrine", 66, 6), p("ambre", 40, 3), p("recettes", 20, 3), p("notes", 10, 2)],
            fiveHour: [WindowSummary(start: Date().addingTimeInterval(-2 * day), end: Date().addingTimeInterval(-2 * day + 18000), usedPercentage: 30),
                       WindowSummary(start: Date().addingTimeInterval(-day), end: Date().addingTimeInterval(-day + 18000), usedPercentage: 55)],
            totalCostUSD: 136,
            days: [1, 1, 9, 7].enumerated().map { i, share in
                DayUsage(day: Calendar.current.startOfDay(for: Date().addingTimeInterval(Double(i - 3) * day)), costUSD: share * 9, share: share)
            })
        let past = [55, 25, 70, nil, 40].enumerated().map { i, pct in  // plus récente d'abord
            WeekSummary(start: Date().addingTimeInterval(-Double(i + 1) * 7 * day - 3 * day),
                        end: Date().addingTimeInterval(-Double(i) * 7 * day - 3 * day), isCurrent: false,
                        usedPercentage: pct.map(Double.init), projects: [], fiveHour: [], totalCostUSD: 380)
        }
        return [current] + past
    }()

    private static let widgetNow = ISO8601DateFormatter().date(from: "2026-12-17T10:00:00Z")!

    private static func widgetContent(writtenAt: Date) -> WidgetContent {
        WidgetContent(
            writtenAt: writtenAt,
            week: .init(usedPercentage: 78, resetsAt: widgetNow.addingTimeInterval(2 * 86400)),
            fiveHour: .init(usedPercentage: 42, resetsAt: widgetNow.addingTimeInterval(3 * 3600)),
            projects: "site-vitrine 6 % · ambre 3 % · recettes 3 %",
            days: [(1, 2.0), (2, 4), (3, 0.3), (8, 6), (9, 3), (10, 5), (14, 7), (15, 1), (16, 8), (17, 4)].map { d, share -> DayUsage in
                DayUsage(day: Calendar.current.date(byAdding: .day, value: d - 17, to: Calendar.current.startOfDay(for: widgetNow))!,
                         costUSD: share * 5, share: share)
            } + [DayUsage(day: Calendar.current.date(byAdding: .day, value: -11, to: Calendar.current.startOfDay(for: widgetNow))!,
                          costUSD: 241, share: nil)])
    }

    private static var widgetCases: [(String, AnyView)] {
        let fresh = widgetContent(writtenAt: widgetNow.addingTimeInterval(-60))
        let old = widgetContent(writtenAt: widgetNow.addingTimeInterval(-6 * 3600))
        func small(_ c: WidgetContent?, _ k: WidgetContent.Kind) -> AnyView {
            AnyView(LimitWidgetView(content: c, kind: k, now: widgetNow).padding(16).frame(width: 170, height: 170))
        }
        func medium(_ c: WidgetContent?) -> AnyView {
            AnyView(LimitsProjectsWidgetView(content: c, now: widgetNow).padding(16).frame(width: 364, height: 170))
        }
        return [
            ("widget-petit-semaine", small(fresh, .week)), ("widget-petit-5h", small(fresh, .fiveHour)),
            ("widget-aujourdhui", AnyView(TodayWidgetView(content: fresh, now: widgetNow).padding(16).frame(width: 170, height: 170))),
            ("widget-semaine-jours", AnyView(WeekDaysWidgetView(content: fresh, now: widgetNow).padding(16).frame(width: 364, height: 170))),
            ("widget-mois", AnyView(MonthWidgetView(content: fresh, now: widgetNow).padding(16).frame(width: 364, height: 382))),
            ("widget-moyen", medium(fresh)), ("widget-moyen-vieux", medium(old)), ("widget-vide", medium(nil)),
        ]
    }

    private static var cases: [(String, AnyView)] {
        func panel(_ snapshot: Snapshot, _ status: Connection.Status = .connected, notice: String? = nil,
                   error: String? = nil, weeks: [WeekSummary] = []) -> AnyView {
            AnyView(SessionPanel(snapshot: snapshot, errorMessage: error, status: status, migrationNotice: notice, weeks: weeks))
        }
        return [
            ("etats", panel(fourStates)),
            ("reprendre", panel(resume)),
            ("vide", panel(empty)),
            ("jauges", panel(fullGauges)),
            ("apercu", panel(empty, weeks: fakeWeeks)),
            ("historique-projets", AnyView(HistoryContent(weeks: fakeWeeks, projects: [
                ProjectSummary(project: "/a", name: "site-vitrine", recentCostUSD: 75, recentShare: 8, totalCostUSD: 410, totalShare: 31),
                ProjectSummary(project: "/b", name: "ambre", recentCostUSD: 66, recentShare: 7, totalCostUSD: 66, totalShare: 7),
                ProjectSummary(project: "/c", name: "recettes", recentCostUSD: 17, recentShare: nil, totalCostUSD: 17, totalShare: nil),
                ProjectSummary(project: "/d", name: "ancien-site", recentCostUSD: 0, recentShare: nil, totalCostUSD: 120, totalShare: nil),
            ], isCollecting: false, selection: .projects).frame(width: 760, height: 540))),
            ("historique-semaine", AnyView(HistoryContent(weeks: fakeWeeks, projects: [], isCollecting: false).frame(width: 760, height: 540))),
            ("migration", panel(empty, notice: Connection.migrationText)),
            ("brancher-applications", panel(empty, .notInApplications)),
            ("brancher", panel(empty, .disconnected)),
            ("brancher-echec", panel(empty, .failed("Le fichier ~/.claude/settings.json n'est pas un JSON valide."))),
            ("ligne-sans-verre", AnyView(SessionRow(row: fourStates.rows[0]) {}.frame(width: 360).padding(10))),
            ("barre", AnyView(HStack(spacing: 18) {
                MenuBarLabel(state: .waiting, waiting: 2, appDelegate: AppDelegate())
                MenuBarLabel(state: .error, waiting: 0, appDelegate: AppDelegate())
                MenuBarLabel(state: .working, waiting: 0, appDelegate: AppDelegate())
                MenuBarLabel(state: .done, waiting: 0, appDelegate: AppDelegate())
            }.padding(10))),
        ]
    }

    @Test(.enabled(if: folder != nil)) func renderEveryCase() throws {
        let folder = URL(fileURLWithPath: try #require(Self.folder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, view) in Self.cases + Self.widgetCases {
            for dark in [false, true] {
                // ImageRenderer rend le verre et les contrôles AppKit tout blancs : on dessine une vraie NSHostingView.
                // Le contenu posé sur le verre y sort quand même noir (vibrance non capturée) : voir « ligne-sans-verre ».
                let host = NSHostingView(rootView: view.background(dark ? Color(white: 0.13) : Color(white: 0.93)))
                host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                host.frame.size = host.fittingSize
                let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = host.appearance
                window.contentView = host
                host.layoutSubtreeIfNeeded()
                host.displayIfNeeded()
                let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds), "\(name)")
                host.cacheDisplay(in: host.bounds, to: bitmap)
                let png = try #require(bitmap.representation(using: .png, properties: [:]))
                try png.write(to: folder.appendingPathComponent("\(name)-\(dark ? "sombre" : "clair").png"))
            }
        }
    }
}
