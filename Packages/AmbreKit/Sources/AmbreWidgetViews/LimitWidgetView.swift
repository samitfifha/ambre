import AmbreKit
import SwiftUI

/// Titre, pourcentage écrit, jauge et heure de remise à zéro d'une limite.
struct LimitBlock: View {
    let content: WidgetContent
    let kind: WidgetContent.Kind
    let now: Date

    var body: some View {
        // Remise à zéro passée : « 0 % · remise à zéro faite », donc la jauge à 0.
        let percent = content.limit(kind).flatMap { $0.resetsAt > now ? $0.usedPercentage : nil } ?? 0
        VStack(alignment: .leading, spacing: 3) {
            Text(kind == .week ? "Semaine" : "5 h").font(.caption).fontWeight(.semibold)
            Text(content.percentText(kind, now: now)).font(.callout).monospacedDigit()
            // La teinte suit LimitsFooter ; le % écrit la double toujours.
            // Barre dessinée à la main : sur le bureau, macOS rend le Gauge tout blanc (piste comprise) ;
            // l'opacité de la piste, elle, survit au rendu monochrome.
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.2))
                    Capsule().fill(percent >= 90 ? Color.red : percent >= 70 ? .orange : .accentColor)
                        .frame(width: geo.size.width * min(max(Double(percent), 0), 100) / 100)
                }
            }
            .frame(height: 6)
            if let reset = content.resetText(kind, now: now, timeZone: .current) {
                Text(reset).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct UnpluggedView: View {
    var body: some View {
        Text("Branche Ambre").font(.callout).multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

public struct LimitWidgetView: View {
    let content: WidgetContent?
    let kind: WidgetContent.Kind
    let now: Date

    public init(content: WidgetContent?, kind: WidgetContent.Kind, now: Date) {
        self.content = content; self.kind = kind; self.now = now
    }

    public var body: some View {
        if let content {
            VStack(alignment: .leading, spacing: 6) {
                LimitBlock(content: content, kind: kind, now: now)
                if kind == .week, let line = content.staleText(now: now) ?? content.paceText(now: now, timeZone: .current) {
                    Text(line).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.smallLabel(kind: kind, now: now, timeZone: .current))
        } else {
            UnpluggedView()
        }
    }
}
