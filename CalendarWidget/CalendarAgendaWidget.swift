import SwiftUI
import WidgetKit

private struct AgendaEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

private struct AgendaProvider: TimelineProvider {
    func placeholder(in context: Context) -> AgendaEntry { preview }

    func getSnapshot(in context: Context, completion: @escaping (AgendaEntry) -> Void) {
        completion(context.isPreview ? preview : AgendaEntry(date: .now, snapshot: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<AgendaEntry>) -> Void) {
        let now = Date.now
        let calendar = WidgetSnapshot.calendar
        let snapshot = WidgetSnapshot.load()
        let today = calendar.startOfDay(for: now)
        let dayStarts = (1...WidgetSnapshot.agendaDays).compactMap {
            calendar.date(byAdding: .day, value: $0, to: today).map { calendar.startOfDay(for: $0) }
        }
        let ends = snapshot?.timedEventEnds(on: today, calendar: calendar).filter { $0 > now } ?? []
        let entries = ([now] + ends + dayStarts).map { AgendaEntry(date: $0, snapshot: snapshot) }
        let policy = dayStarts.first.map(TimelineReloadPolicy.after) ?? .atEnd
        completion(Timeline(entries: entries, policy: policy))
    }

    private var preview: AgendaEntry {
        let now = Date.now
        let calendar = WidgetSnapshot.calendar
        let today = WidgetSnapshot.dayKey(now, calendar: calendar)
        let tomorrow = WidgetSnapshot.dayKey(calendar.date(byAdding: .day, value: 1, to: now) ?? now, calendar: calendar)
        return AgendaEntry(date: now, snapshot: WidgetSnapshot(through: tomorrow, events: [
            WidgetEvent(id: "1", title: "Day off", day: today, color: healthRGB, start: nil, end: nil),
            WidgetEvent(id: "2", title: "Design review", day: tomorrow, color: workRGB, start: 600, end: 660),
            WidgetEvent(id: "3", title: "Lunch", day: tomorrow, color: personalRGB, start: 750, end: 810),
        ]))
    }
}

@main struct CalendarAgendaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: AgendaProvider()) { entry in
            CalendarWidgetView(entry: entry)
                .padding(12)
                .containerBackground(surfaceColor, for: .widget)
        }
        .configurationDisplayName("Month & Agenda")
        .description("See this month and your upcoming events.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

private struct CalendarWidgetView: View {
    let entry: AgendaEntry
    private let calendar = WidgetSnapshot.calendar
    private var today: Date { calendar.startOfDay(for: entry.date) }
    private let todayColor = Color(rgb: 0xad451b)
    private let mutedDate = Color(rgb: 0x6e7685)
    private let monthHeaderHeight: CGFloat = 19

    var body: some View {
        GeometryReader { geometry in
            let monthWidth = geometry.size.width * 0.43
            HStack(alignment: .top, spacing: 17) {
                monthPanel(width: monthWidth, height: geometry.size.height)
                    .frame(width: monthWidth)
                agenda
            }
        }
    }

    @ViewBuilder private func monthPanel(width: CGFloat, height: CGFloat) -> some View {
        let rowHeight = max(1, (height - monthHeaderHeight - 8) / 7)
        let firstColumnCenter = width / 14
        if let url = WidgetSnapshot.datePickerURL {
            Link(destination: url) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(dateLabel(today, template: "MMMy"))
                        .font(.custom("Mulish", fixedSize: 12).weight(.semibold))
                        .foregroundStyle(textStrong)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(height: monthHeaderHeight)
                        .padding(.leading, max(0, firstColumnCenter - 5))
                    monthGrid(rowHeight: rowHeight)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose a date")
            .accessibilityValue(Text(dateLabel(today, template: "EEEEMMMMd")))
        }
    }

    private func monthGrid(rowHeight: CGFloat) -> some View {
        let first = monthGridStart(today, calendar: calendar)
        return VStack(spacing: 1) {
            HStack(spacing: 0) {
                ForEach(0..<7) { index in
                    Text(calendar.veryShortStandaloneWeekdaySymbols[(index + 1) % 7])
                        .foregroundStyle(mutedDate)
                        .frame(maxWidth: .infinity, minHeight: rowHeight)
                }
            }
            ForEach(0..<6) { week in
                HStack(spacing: 0) {
                    ForEach(0..<7) { index in
                        let date = calendar.date(byAdding: .day, value: week * 7 + index, to: first) ?? first
                        let color = calendar.isDate(date, equalTo: today, toGranularity: .month) ? textSecondary : mutedDate
                        MonthDayLabel(day: calendar.component(.day, from: date).formatted(), selected: date == today,
                                      color: color, height: rowHeight)
                            .font(.custom("Mulish", fixedSize: 10))
                            .padding(.horizontal, 1)
                    }
                }
            }
        }
        .font(.custom("Mulish", fixedSize: 11))
        .accessibilityElement(children: .ignore)
    }

    private var agenda: some View {
        Group {
            if let snapshot = entry.snapshot, snapshot.through >= WidgetSnapshot.dayKey(today, calendar: calendar) {
                let groups = upcoming(snapshot)
                if groups.isEmpty {
                    agendaMessage("No upcoming events")
                } else {
                    ViewThatFits(in: .vertical) {
                        agendaRows(groups, limit: 3)
                        agendaRows(groups, limit: 2)
                        agendaRows(groups, limit: 1)
                    }
                }
            } else {
                agendaMessage("Open Calendar to sync")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func agendaRows(_ groups: [(day: Date, events: [WidgetEvent])], limit: Int) -> some View {
        let visible = Set(groups.flatMap(\.events).prefix(limit).map(\.id))
        return VStack(alignment: .leading, spacing: 6) {
            ForEach(groups, id: \.day) { group in
                let events = group.events.filter { visible.contains($0.id) }
                if !events.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(agendaDateLabel(group.day))
                            .font(.custom("Mulish", fixedSize: 11).weight(.bold))
                            .foregroundStyle(textStrong)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(events) { event in eventRow(event) }
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func upcoming(_ snapshot: WidgetSnapshot) -> [(day: Date, events: [WidgetEvent])] {
        let events = snapshot.upcoming(from: entry.date, calendar: calendar)
        return (0..<WidgetSnapshot.agendaDays).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
            let key = WidgetSnapshot.dayKey(day, calendar: calendar)
            let items = events.filter { $0.day == key }
            return items.isEmpty ? nil : (day, items)
        }
    }

    private func agendaMessage(_ message: LocalizedStringKey) -> some View {
        Text(message)
            .font(.custom("Mulish", fixedSize: 12).weight(.medium))
            .foregroundStyle(textSecondary)
            .padding(.top, 3)
    }

    private func eventRow(_ event: WidgetEvent) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(event.title)
                .font(.custom("Mulish", fixedSize: 12).weight(.semibold))
                .foregroundStyle(mixed(event.color, textStrongRGB, weight: 0.35))
                .lineLimit(1)
            if let start = event.start, let end = event.end {
                Text("\(eventTime(start)) – \(eventTime(end))")
                    .font(.custom("Mulish", fixedSize: 10).weight(.medium))
                    .foregroundStyle(hourLabelColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityLabel(Text("\(clockLabel(start)) to \(clockLabel(end))"))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(mixed(event.color, surfaceRGB, weight: event.start == nil ? 0.28 : 0.24),
                    in: RoundedRectangle(cornerRadius: 6))
        .privacySensitive()
        .accessibilityElement(children: .combine)
    }

    private func agendaDateLabel(_ day: Date) -> AttributedString {
        let style = Date.FormatStyle(locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day()
        var label = day.formatted(style.attributed)
        if day == today {
            for run in label.runs where run.attributes.foundation.dateField == .day {
                label[run.range].swiftUI.foregroundColor = todayColor
            }
        }
        return label
    }

    private func dateLabel(_ date: Date, template: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}
