import AmbreKit
import AmbreWidgetViews
import SwiftUI
import WidgetKit

struct Entry: TimelineEntry {
    let date: Date
    let content: WidgetContent?
}

private func readTimeline(now: Date) -> Timeline<Entry> {
    let content = WidgetContent.read(from: WidgetContent.userFileURL)
    // Une entrée par heure : le rythme et « demain » restent justes sans que l'app écrive.
    let next = content?.nextRefresh(after: now)
    let entries = WidgetContent.timelineDates(from: now, until: next).map { Entry(date: $0, content: content) }
    return Timeline(entries: entries, policy: next.map { .after($0) } ?? .atEnd)
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { Entry(date: .now, content: nil) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        completion(readTimeline(now: .now).entries[0])
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(readTimeline(now: .now))
    }
}

extension View {
    fileprivate func widgetFrame() -> some View {
        containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(URL(string: "ambre://historique"))
    }
}

// Deux widgets plutôt qu'un réglage : sur macOS, le choix fait dans « Modifier le widget »
// n'arrivait jamais à l'extension (elle recevait toujours la valeur par défaut).
struct LimiteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "limite", provider: Provider()) { entry in
            LimitWidgetView(content: entry.content, kind: .week, now: entry.date).widgetFrame()
        }
        .configurationDisplayName("Limite semaine")
        .supportedFamilies([.systemSmall])
    }
}

struct LimiteCinqHeuresWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "limite-5h", provider: Provider()) { entry in
            LimitWidgetView(content: entry.content, kind: .fiveHour, now: entry.date).widgetFrame()
        }
        .configurationDisplayName("Limite 5 h")
        .supportedFamilies([.systemSmall])
    }
}

struct LimitesProjetsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "limites-projets", provider: Provider()) { entry in
            LimitsProjectsWidgetView(content: entry.content, now: entry.date).widgetFrame()
        }
        .configurationDisplayName("Limites et projets")
        .supportedFamilies([.systemMedium])
    }
}

struct AujourdhuiWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "aujourdhui", provider: Provider()) { entry in
            TodayWidgetView(content: entry.content, now: entry.date).widgetFrame()
        }
        .configurationDisplayName("Aujourd'hui")
        .description("La part de la semaine prise aujourd'hui, et hier.")
        .supportedFamilies([.systemSmall])
    }
}

struct SemaineJoursWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "semaine-jours", provider: Provider()) { entry in
            WeekDaysWidgetView(content: entry.content, now: entry.date).widgetFrame()
        }
        .configurationDisplayName("Semaine jour par jour")
        .description("Lundi à dimanche : ce que chaque jour a pris de la limite hebdo.")
        .supportedFamilies([.systemMedium])
    }
}

struct MoisWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "mois", provider: Provider()) { entry in
            MonthWidgetView(content: entry.content, now: entry.date).widgetFrame()
        }
        .configurationDisplayName("Calendrier du mois")
        .description("Chaque jour du mois avec sa part de la limite hebdo, puis les limites et les projets.")
        .supportedFamilies([.systemLarge])
    }
}

@main
struct AmbreWidgets: WidgetBundle {
    var body: some Widget {
        LimiteWidget()
        LimiteCinqHeuresWidget()
        LimitesProjetsWidget()
        AujourdhuiWidget()
        SemaineJoursWidget()
        MoisWidget()
    }
}
