import AmbreKit
import SwiftUI

public struct LimitsProjectsWidgetView: View {
    let content: WidgetContent?
    let now: Date

    public init(content: WidgetContent?, now: Date) {
        self.content = content; self.now = now
    }

    public var body: some View {
        if let content {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 16) {
                    LimitBlock(content: content, kind: .week, now: now)
                    LimitBlock(content: content, kind: .fiveHour, now: now)
                }
                if let line = content.staleText(now: now) ?? content.paceText(now: now, timeZone: .current) {
                    Text(line).font(.caption).foregroundStyle(.secondary)
                }
                if let projects = content.projects {
                    Text(projects).font(.caption).lineLimit(2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(content.mediumLabel(now: now, timeZone: .current))
        } else {
            UnpluggedView()
        }
    }
}
