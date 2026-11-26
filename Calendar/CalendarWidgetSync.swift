import Foundation
import WidgetKit

enum CalendarWidgetSync {
    static func publish(_ events: [CalendarEvent], now: Date = .now) {
        let calendar = WidgetSnapshot.calendar
        let today = calendar.startOfDay(for: now)
        guard let last = calendar.date(byAdding: .day, value: WidgetSnapshot.cacheDays - 1, to: today) else { return }
        let firstKey = WidgetSnapshot.dayKey(today, calendar: calendar)
        let lastKey = WidgetSnapshot.dayKey(last, calendar: calendar)
        let ordered = events.map { event in
            WidgetEvent(id: event.id, title: event.title, day: WidgetSnapshot.dayKey(event.date, calendar: calendar),
                        color: event.calendar.rgb, start: event.allDay ? nil : event.start, end: event.allDay ? nil : event.end)
        }.filter { (firstKey...lastKey).contains($0.day) }.sorted {
            ($0.day, $0.start ?? -1, $0.title, $0.id) < ($1.day, $1.start ?? -1, $1.title, $1.id)
        }
        let snapshot = WidgetSnapshot(through: lastKey, events: ordered)
        if snapshot.saveIfChanged() { WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind) }
    }

    static func clear() {
        WidgetSnapshot.clear()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.kind)
    }
}
