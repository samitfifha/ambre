import AmbreKit
import SwiftUI

/// Même barre que les jauges : la piste survit au rendu monochrome du bureau.
private struct Bar: View {
    let level: Double
    var vertical = false

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: vertical ? .bottom : .leading) {
                Capsule().fill(.primary.opacity(0.2))
                Capsule().fill(Color.accentColor)
                    .frame(width: vertical ? nil : geo.size.width * level, height: vertical ? geo.size.height * level : nil)
            }
        }
    }
}

private func letter(_ date: Date, _ calendar: Calendar) -> String {
    ["D", "L", "M", "M", "J", "V", "S"][calendar.component(.weekday, from: date) - 1]
}

/// Moyen : la semaine du calendrier, lundi à dimanche, une colonne par jour.
public struct WeekDaysWidgetView: View {
    let content: WidgetContent?
    let now: Date
    let calendar: Calendar

    public init(content: WidgetContent?, now: Date, calendar: Calendar = .current) {
        self.content = content; self.now = now; self.calendar = calendar
    }

    public var body: some View {
        if let content {
            let days = WidgetContent.weekDays(containing: now, calendar: calendar)
            let usages = days.map { content.usage(on: $0, calendar: calendar) }
            let heights = usages.map(content.level)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Semaine").font(.caption).fontWeight(.semibold)
                    Text(content.percentText(.week, now: now)).font(.caption).monospacedDigit()
                    Spacer()
                    if let line = content.staleText(now: now) ?? content.paceText(now: now, timeZone: calendar.timeZone) {
                        Text(line).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                HStack(alignment: .bottom, spacing: 8) {
                    ForEach(days.indices, id: \.self) { i in
                        let today = calendar.isDate(days[i], inSameDayAs: now)
                        VStack(spacing: 3) {
                            Text(HistoryFormat.dayValue(usages[i])).font(.system(size: 9)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.7)
                            Bar(level: heights[i], vertical: true).frame(width: 10)
                            Text(letter(days[i], calendar)).font(.caption2).fontWeight(today ? .bold : .regular)
                                .foregroundStyle(today ? Color.accentColor : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .opacity(days[i] > now ? 0.4 : 1)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([content.spoken(.week, now: now, timeZone: calendar.timeZone),
                                 "jour par jour : " + content.spokenDays(days, calendar: calendar),
                                 content.staleText(now: now)].compactMap { $0 }.joined(separator: ". "))
        } else {
            UnpluggedView()
        }
    }
}

/// Grand : le mois en calendrier, chaque jour avec sa barre et sa valeur, puis les limites et les projets.
public struct MonthWidgetView: View {
    let content: WidgetContent?
    let now: Date
    let calendar: Calendar

    public init(content: WidgetContent?, now: Date, calendar: Calendar = .current) {
        self.content = content; self.now = now; self.calendar = calendar
    }

    public var body: some View {
        if let content {
            let grid = WidgetContent.monthGrid(containing: now, calendar: calendar)
            let usages = grid.map { $0.flatMap { content.usage(on: $0, calendar: calendar) } }
            let heights = usages.map(content.level)
            let weekdays = ["L", "M", "M", "J", "V", "S", "D"]
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(HistoryFormat.month(now, timeZone: calendar.timeZone).capitalized).font(.headline)
                    Spacer()
                    Text("semaine \(content.percentText(.week, now: now)) · 5 h \(content.percentText(.fiveHour, now: now))")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
                // Des lignes qui se partagent la hauteur : la grille remplit le widget, sans vide en bas.
                HStack(spacing: 4) {
                    ForEach(weekdays.indices, id: \.self) { i in
                        Text(weekdays[i]).font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    }
                }
                ForEach(Array(stride(from: 0, to: grid.count, by: 7)), id: \.self) { row in
                    HStack(spacing: 4) {
                        ForEach(row..<min(row + 7, grid.count), id: \.self) { i in
                            Group {
                                if let day = grid[i] {
                                    let today = calendar.isDate(day, inSameDayAs: now)
                                    VStack(spacing: 2) {
                                        Text("\(calendar.component(.day, from: day))").font(.caption2)
                                            .fontWeight(today ? .bold : .regular)
                                            .foregroundStyle(today ? Color.accentColor : .primary)
                                        Bar(level: heights[i]).frame(height: 4)
                                        Text(day > now ? " " : HistoryFormat.dayValue(usages[i])).font(.system(size: 8))
                                            .monospacedDigit().foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                    .opacity(day > now ? 0.4 : 1)
                                } else {
                                    Color.clear
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        // Dernière ligne incomplète : des cases vides gardent les colonnes alignées.
                        ForEach(0..<(7 - min(7, grid.count - row)), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                    }
                    .frame(maxHeight: .infinity)
                }
                if let line = content.staleText(now: now) ?? content.paceText(now: now, timeZone: calendar.timeZone) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                if let projects = content.projects {
                    Text(projects).font(.caption).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([content.mediumLabel(now: now, timeZone: calendar.timeZone),
                                 HistoryFormat.month(now, timeZone: calendar.timeZone) + ", jour par jour : "
                                     + content.spokenDays(grid.compactMap { $0 }.filter { $0 <= now }, calendar: calendar)]
                .joined(separator: ". "))
        } else {
            UnpluggedView()
        }
    }
}

/// Petit : la part de la semaine prise aujourd'hui, comparée à hier.
public struct TodayWidgetView: View {
    let content: WidgetContent?
    let now: Date
    let calendar: Calendar

    public init(content: WidgetContent?, now: Date, calendar: Calendar = .current) {
        self.content = content; self.now = now; self.calendar = calendar
    }

    public var body: some View {
        if let content {
            let today = content.usage(on: now, calendar: calendar)
            let yesterdayDate = calendar.date(byAdding: .day, value: -1, to: now)!
            let yesterday = content.usage(on: yesterdayDate, calendar: calendar)
            let cost = HistoryFormat.cost(today?.costUSD ?? 0)
            VStack(alignment: .leading, spacing: 4) {
                Text("Aujourd'hui").font(.caption).fontWeight(.semibold)
                Text(HistoryFormat.dayValue(today)).font(.title).monospacedDigit()
                if today?.share != nil { Text("de la semaine").font(.caption2).foregroundStyle(.secondary) }
                Text(cost).font(.caption2).foregroundStyle(.secondary)
                Spacer(minLength: 0)
                Text(content.staleText(now: now) ?? "hier \(HistoryFormat.dayValue(yesterday))")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(["Aujourd'hui : " + content.spokenValue(on: now, calendar: calendar), cost,
                                 content.staleText(now: now) ?? "hier " + content.spokenValue(on: yesterdayDate, calendar: calendar)]
                .joined(separator: ", "))
        } else {
            UnpluggedView()
        }
    }
}
