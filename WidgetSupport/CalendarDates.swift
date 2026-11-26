import Foundation

let gregorian = Calendar(identifier: .gregorian)

func addingDays(_ count: Int, to date: Date) -> Date {
    gregorian.date(byAdding: .day, value: count, to: date) ?? date
}

func monday(_ date: Date, calendar: Calendar = gregorian) -> Date {
    let offset = (calendar.component(.weekday, from: date) + 5) % 7
    return calendar.date(byAdding: .day, value: -offset, to: date) ?? date
}

func monthGridStart(_ date: Date, calendar: Calendar = gregorian) -> Date {
    let first = calendar.dateInterval(of: .month, for: date)?.start ?? date
    return monday(first, calendar: calendar)
}

func dateLabel(_ date: Date, _ pattern: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = pattern
    return formatter.string(from: date)
}

func clockLabel(_ minute: Int) -> String {
    String(format: "%02d:%02d", minute / 60, minute % 60)
}

func eventTime(_ minute: Int) -> String {
    minute % 60 == 0 ? String(minute / 60) : String(clockLabel(minute).dropFirst(minute < 600 ? 1 : 0))
}
